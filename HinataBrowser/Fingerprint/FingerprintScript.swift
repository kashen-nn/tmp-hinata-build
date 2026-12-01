import Foundation

/// 指纹伪装核心脚本构建器（合并版：v2 结构 + 审计修复核心）
///
/// 本文件替换 v2 原脚本。保留 v2 做对的两点：
///  - 属性同时覆写宿主原型（Navigator.prototype / Screen.prototype），
///    堵住"读原型 getter 拿真值"的探测路径；
///  - 被覆写的函数补齐 name / length，toString 返回 [native code]。
///
/// 修掉 v2（及 v1）未修的真漏洞：
///  1. **时区整套一致** —— 偏移按瞬间用 Intl 计算（带夏令时），Date 的
///     本地读写、toString 家族、toLocale*、Intl 默认时区全部对齐环境
///     时区。v2 仍是"常量偏移 + 只在缺失时填的 Intl 钩子"，在 WebKit
///     里永远不触发，等于没改。
///  2. **deviceMemory 按 Octo 注入** —— Octo 3.2.0 的 fingerprint.js
///     是配置驱动注入（Navigator.prototype + WorkerNavigator）。
///     Mitchell 2026-12-01 指示"跟他做的一模一样"，覆盖此前"真 Safari
///     没有这个 API 所以不注入"的判断。
///  3. **表单快照走原生通道** —— 提交时经 WKScriptMessageHandler 直送
///     App 原生侧存储，页面脚本读不到；v2 仍放在 window.__hbForm 全局
///     变量里（含密码字段，任何页面脚本可读）。
///  4. **回读噪声已移除（对齐 Octo）** —— 核过 Octo 3.2.0 的
///     fingerprint.js：它不覆写 getImageData / readPixels /
///     getChannelData，同型号真机的回读哈希本就一致，加噪声反而与
///     所有真机不同。此前的内容定种子噪声已按 Mitchell 指示删除，
///     Canvas/WebGL/音频回读全部原样（WebGL 厂商/渲染器字符串照常
///     按预设报）。canvasNoise/audioNoise 字段仅为 JSON 兼容保留。
///  5. **WebRTC 补全** —— currentLocalDescription /
///     pendingLocalDescription 一并改写；icecandidate 监听可正确移除。
///  6. **语音异步、定位 watch 编号递增** —— 与真实 Safari 行为一致。
///  7. **传感器封死** —— devicemotion/deviceorientation 不上报真实
///     校准数据，权限请求一律 denied。
///  8. **Date 构造函数整体替换（对齐 Octo）** —— 无时区标记的日期
///     字符串按环境时区的墙上时间解释，多参数构造同理，Date.parse
///     同步处理；Octo 的 fingerprint.js 正是这么做的，此前本脚本只
///     改了 getter/setter，字符串解析仍按真机时区。
///  9. **Worker 覆盖（对齐 Octo）** —— WKUserScript 进不了 Worker，
///     Octo 的解法是页面脚本拦 Blob/Worker 构造：把配置 + Worker 版
///     指纹核心拼到 Worker 代码最前面（blob 型靠同步 XHR 取源码，
///     网址型靠 importScripts 转引），location 改回原地址；动手前先
///     探 CSP，禁 blob Worker 的站点整体放行不拦。本脚本照此移植。
///  10. **v3.0 移植项** —— 语音列表返回真机真实语音对象（按名匹配
///     策展清单，未命中才用字面量）；StorageManager 配额覆写（2 GiB，
///     页面与 Worker 同步）；存储预置（storage 为空时写入一个通用
///     键）；环境自洽性检查在 Models/ProfileEditorView（屏幕/DPR/
///     核数/deviceMemory 与预设比对 + 语言时区同区检查）。
///
/// 没有移植 v2 的三处"伪装"（有害无益）：matchMedia 假对象（语义错误
/// 且 instanceof 一测就穿）、performance.now 随机抖动（数值会倒退）、
/// 字体 check() 谎报（与画布实测宽度对不上）。WebGPU adapter 信息真机
/// 本就报 Apple，未做改写（v2 的改法返回普通对象，同样可测）。
///
/// 诚实边界：跑在 WebKit 上，TLS 指纹、IMEI/MAC 无法修改；WebRTC 的
/// UDP 实际流量不走代理配置（JS 可见面已全部改写）。
enum FingerprintScript {

    private static func jsString(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return text
    }

    static func source(for profile: BrowserProfile, geo: GeoResult?) -> String {
        let shortLang = String(profile.language.prefix(2))
        let hasGeo = (geo?.latitude != nil && geo?.longitude != nil)

        var js = template
        js = js.replacingOccurrences(of: "__SEED__", with: String(profile.seed))
        js = js.replacingOccurrences(of: "__LANG_SHORT__", with: jsString(shortLang))
        js = js.replacingOccurrences(of: "__LANG__", with: jsString(profile.language))
        js = js.replacingOccurrences(of: "__HC__", with: String(profile.hardwareConcurrency))
        js = js.replacingOccurrences(of: "__DEVMEM__", with: String(profile.deviceMemory))
        js = js.replacingOccurrences(of: "__UA__", with: jsString(profile.userAgent))
        js = js.replacingOccurrences(of: "__PLATFORM__", with: jsString(profile.platform))
        js = js.replacingOccurrences(of: "__DPR__", with: String(profile.devicePixelRatio))
        js = js.replacingOccurrences(of: "__SW__", with: String(profile.screenWidth))
        js = js.replacingOccurrences(of: "__SH__", with: String(profile.screenHeight))
        js = js.replacingOccurrences(of: "__TZ__", with: jsString(profile.timezoneID))
        js = js.replacingOccurrences(of: "__GLV__", with: jsString(profile.webGLVendor))
        js = js.replacingOccurrences(of: "__GLR__", with: jsString(profile.webGLRenderer))
        js = js.replacingOccurrences(of: "__RTCMODE__", with: jsString(profile.webrtcMode))
        js = js.replacingOccurrences(of: "__EXITIP__", with: jsString(geo?.ip ?? ""))
        js = js.replacingOccurrences(of: "__HASGEO__", with: hasGeo ? "true" : "false")
        js = js.replacingOccurrences(of: "__GEOLAT__", with: String(geo?.latitude ?? 0))
        js = js.replacingOccurrences(of: "__GEOLON__", with: String(geo?.longitude ?? 0))
        return js
    }

    private static let template = #"""
    (() => {
      try {
        let s = (__SEED__) >>> 0;
        const rand = () => {
          s |= 0; s = s + 0x6D2B79F5 | 0;
          let t = Math.imul(s ^ s >>> 15, 1 | s);
          t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
          return ((t ^ t >>> 14) >>> 0) / 4294967296;
        };
        const prng = (seed) => {
          let x = seed >>> 0;
          return () => {
            x |= 0; x = x + 0x6D2B79F5 | 0;
            let t = Math.imul(x ^ x >>> 15, 1 | x);
            t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
            return ((t ^ t >>> 14) >>> 0) / 4294967296;
          };
        };
        // Patched functions stringify as native code and carry a native
        // name/length, so Function.prototype.toString and fn.name probes
        // see nothing unusual.
        const nativeNames = new WeakMap();
        const shield = (fn, name, arity) => {
          try { nativeNames.set(fn, 'function ' + name + '() { [native code] }'); } catch (e) {}
          try { Object.defineProperty(fn, 'name', { value: name, configurable: true }); } catch (e) {}
          if (typeof arity === 'number') {
            try { Object.defineProperty(fn, 'length', { value: arity, configurable: true }); } catch (e) {}
          }
          return fn;
        };
        try {
          const origFnToString = Function.prototype.toString;
          const patchedToString = function () {
            try { if (nativeNames.has(this)) { return nativeNames.get(this); } } catch (e) {}
            return origFnToString.call(this);
          };
          Function.prototype.toString = patchedToString;
          shield(patchedToString, 'toString', 0);
        } catch (e) {}
        // Define a spoofed accessor on the instance AND mirror it onto
        // the host prototype (Navigator.prototype etc.), so reading the
        // value through the prototype getter cannot reach the real one.
        const def = (obj, prop, val, copy) => {
          try {
            const getter = shield(function () { return copy ? val.slice() : val; }, 'get ' + prop, 0);
            Object.defineProperty(obj, prop, { get: getter, configurable: true, enumerable: true });
            try {
              const proto = Object.getPrototypeOf(obj);
              if (proto && proto !== Object.prototype) {
                const d = Object.getOwnPropertyDescriptor(proto, prop);
                if (d && d.get) {
                  Object.defineProperty(proto, prop, {
                    get: getter, set: d.set, configurable: true, enumerable: d.enumerable
                  });
                }
              }
            } catch (e) {}
          } catch (e) {}
        };
        def(navigator, 'language', __LANG__);
        def(navigator, 'languages', [__LANG__, __LANG_SHORT__], true);
        def(navigator, 'hardwareConcurrency', __HC__);
        def(navigator, 'maxTouchPoints', 5);
        def(navigator, 'platform', __PLATFORM__);
        def(navigator, 'vendor', 'Apple Computer, Inc.');
        def(screen, 'width', __SW__);
        def(screen, 'height', __SH__);
        def(screen, 'availWidth', __SW__);
        def(screen, 'availHeight', __SH__);
        def(screen, 'colorDepth', 24);
        def(screen, 'pixelDepth', 24);
        def(window, 'devicePixelRatio', __DPR__);
        // deviceMemory: Octo injects it from the profile config on
        // Navigator.prototype; mirrored here (Mitchell: match Octo).
        def(navigator, 'deviceMemory', __DEVMEM__);
        // The full profile config in one object; the worker bootstrap
        // serializes it into worker code (the role __FP_CONFIG plays
        // in Octo's fingerprint.js).
        const CFG = {
          seed: __SEED__, language: __LANG__, languages: [__LANG__, __LANG_SHORT__],
          platform: __PLATFORM__, hardwareConcurrency: __HC__, deviceMemory: __DEVMEM__,
          timezone: __TZ__, userAgent: __UA__,
          screen: { width: __SW__, height: __SH__, devicePixelRatio: __DPR__ },
          webglVendor: __GLV__, webglRenderer: __GLR__,
          webrtcMode: __RTCMODE__, exitIP: __EXITIP__,
          geo: __HASGEO__ ? { latitude: __GEOLAT__, longitude: __GEOLON__ } : null,
          storageQuota: 2147483648
        };
        // ---- Timezone: every surface agrees on the profile zone ----
        const TZ = __TZ__;
        try {
          // Original local getters, captured before any patching: the
          // Date-constructor layer needs them to recover the wall-clock
          // fields a device-local parse produced.
          const origLocalGetters = {
            getFullYear: Date.prototype.getFullYear, getMonth: Date.prototype.getMonth,
            getDate: Date.prototype.getDate, getHours: Date.prototype.getHours,
            getMinutes: Date.prototype.getMinutes, getSeconds: Date.prototype.getSeconds,
            getMilliseconds: Date.prototype.getMilliseconds
          };
          const dtfParts = new Intl.DateTimeFormat('en-US', {
            timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit',
            hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23'
          });
          const offsetCache = new Map();
          const tzOffsetMs = (ms) => {
            const key = Math.floor(ms / 1000);
            let v = offsetCache.get(key);
            if (v !== undefined) { return v; }
            const parts = dtfParts.formatToParts(new Date(ms));
            const p = {};
            for (const x of parts) { p[x.type] = x.value; }
            const asUTC = Date.UTC(+p.year, +p.month - 1, +p.day, (+p.hour) % 24, +p.minute, +p.second);
            v = asUTC - key * 1000;
            if (offsetCache.size > 512) { offsetCache.clear(); }
            offsetCache.set(key, v);
            return v;
          };
          // Wall-clock reading (as a UTC ms value) -> the instant whose
          // profile-zone wall time equals it. Two passes settle DST.
          const wallToInstant = (wallMs) => {
            if (!isFinite(wallMs)) { return wallMs; }
            let t = wallMs - tzOffsetMs(wallMs);
            t = wallMs - tzOffsetMs(t);
            return t;
          };
          // The instant's device-local fields, reinterpreted as UTC:
          // recovers the numbers a device-zone parse started from.
          const deviceWallMs = (ms) => {
            const d = new Date(ms);
            return Date.UTC(
              origLocalGetters.getFullYear.call(d), origLocalGetters.getMonth.call(d),
              origLocalGetters.getDate.call(d), origLocalGetters.getHours.call(d),
              origLocalGetters.getMinutes.call(d), origLocalGetters.getSeconds.call(d),
              origLocalGetters.getMilliseconds.call(d));
          };
          Date.prototype.getTimezoneOffset = shield(function () {
            return -Math.round(tzOffsetMs(this.getTime()) / 60000);
          }, 'getTimezoneOffset', 0);
          const shiftedDate = (d) => new Date(d.getTime() + tzOffsetMs(d.getTime()));
          const patchDate = (name, fn, arity) => {
            try { Date.prototype[name] = shield(fn, name, arity); } catch (e) {}
          };
          patchDate('getFullYear', function () { return shiftedDate(this).getUTCFullYear(); }, 0);
          patchDate('getMonth', function () { return shiftedDate(this).getUTCMonth(); }, 0);
          patchDate('getDate', function () { return shiftedDate(this).getUTCDate(); }, 0);
          patchDate('getDay', function () { return shiftedDate(this).getUTCDay(); }, 0);
          patchDate('getHours', function () { return shiftedDate(this).getUTCHours(); }, 0);
          patchDate('getMinutes', function () { return shiftedDate(this).getUTCMinutes(); }, 0);
          patchDate('getSeconds', function () { return shiftedDate(this).getUTCSeconds(); }, 0);
          const makeSetter = (utcName) => function () {
            const d = shiftedDate(this);
            d[utcName].apply(d, arguments);
            let t = d.getTime() - tzOffsetMs(d.getTime());
            t = d.getTime() - tzOffsetMs(t);
            this.setTime(t);
            return t;
          };
          patchDate('setFullYear', makeSetter('setUTCFullYear'));
          patchDate('setMonth', makeSetter('setUTCMonth'));
          patchDate('setDate', makeSetter('setUTCDate'));
          patchDate('setHours', makeSetter('setUTCHours'));
          patchDate('setMinutes', makeSetter('setUTCMinutes'));
          patchDate('setSeconds', makeSetter('setUTCSeconds'));
          const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
          const MONS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
          const pad2 = (n) => String(n).padStart(2, '0');
          const gmtString = (ms) => {
            const off = tzOffsetMs(ms);
            const sign = off < 0 ? '-' : '+';
            const a = Math.abs(off);
            return 'GMT' + sign + pad2(Math.floor(a / 3600000)) + pad2(Math.round((a % 3600000) / 60000));
          };
          const tzLongName = (ms) => {
            try {
              const f = new Intl.DateTimeFormat(__LANG__, { timeZone: TZ, timeZoneName: 'long' });
              const parts = f.formatToParts(new Date(ms));
              for (const x of parts) { if (x.type === 'timeZoneName') { return x.value; } }
            } catch (e) {}
            return TZ;
          };
          const dateCore = (d) => {
            const sh = shiftedDate(d);
            return DAYS[sh.getUTCDay()] + ' ' + MONS[sh.getUTCMonth()] + ' ' + pad2(sh.getUTCDate()) + ' ' + sh.getUTCFullYear();
          };
          const timeCore = (d) => {
            const sh = shiftedDate(d);
            return pad2(sh.getUTCHours()) + ':' + pad2(sh.getUTCMinutes()) + ':' + pad2(sh.getUTCSeconds());
          };
          patchDate('toString', function () {
            if (isNaN(this.getTime())) { return 'Invalid Date'; }
            return dateCore(this) + ' ' + timeCore(this) + ' ' + gmtString(this.getTime()) + ' (' + tzLongName(this.getTime()) + ')';
          }, 0);
          patchDate('toDateString', function () {
            if (isNaN(this.getTime())) { return 'Invalid Date'; }
            return dateCore(this);
          }, 0);
          patchDate('toTimeString', function () {
            if (isNaN(this.getTime())) { return 'Invalid Date'; }
            return timeCore(this) + ' ' + gmtString(this.getTime()) + ' (' + tzLongName(this.getTime()) + ')';
          }, 0);
          const DATE_FIELDS = ['year', 'month', 'day', 'hour', 'minute', 'second', 'weekday', 'era', 'dayPeriod', 'dateStyle', 'timeStyle'];
          const locWithTZ = (defaults) => function (locales, options) {
            const o = options ? Object.assign({}, options) : {};
            const hasFields = Object.keys(o).some((k) => DATE_FIELDS.indexOf(k) >= 0);
            if (!hasFields) { Object.assign(o, defaults); }
            if (!o.timeZone) { o.timeZone = TZ; }
            return new Intl.DateTimeFormat(locales, o).format(this);
          };
          patchDate('toLocaleString', locWithTZ({ year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric', second: 'numeric' }));
          patchDate('toLocaleDateString', locWithTZ({}));
          patchDate('toLocaleTimeString', locWithTZ({ hour: 'numeric', minute: 'numeric', second: 'numeric' }));
          // Intl: report the profile zone unless the formatter was
          // explicitly constructed with a different one.
          const OrigDTF = Intl.DateTimeFormat;
          const explicitZone = new WeakMap();
          const WrappedDTF = function (locales, options) {
            // Octo's approach: inject the profile zone into the
            // options, so formatting itself (and toLocale*, which
            // builds a formatter without a zone) uses the profile
            // zone — not only the resolvedOptions report.
            const hadZone = !!(options && options.timeZone);
            const opts = hadZone ? options : Object.assign({}, options || {}, { timeZone: TZ });
            const inst = new OrigDTF(locales, opts);
            try { explicitZone.set(inst, hadZone); } catch (e) {}
            return inst;
          };
          WrappedDTF.prototype = OrigDTF.prototype;
          try { WrappedDTF.supportedLocalesOf = OrigDTF.supportedLocalesOf.bind(OrigDTF); } catch (e) {}
          Intl.DateTimeFormat = shield(WrappedDTF, 'DateTimeFormat', 0);
          const origResolved = OrigDTF.prototype.resolvedOptions;
          OrigDTF.prototype.resolvedOptions = shield(function () {
            const o = origResolved.call(this);
            if (!explicitZone.get(this)) { o.timeZone = TZ; }
            return o;
          }, 'resolvedOptions', 0);
          // ---- Date constructor replacement (Octo's layer) ----
          // Strings WITHOUT an explicit zone designator are wall time
          // in the profile zone; date-only strings and strings with
          // Z / GMT / ±hh:mm keep their spec meaning. Multi-argument
          // construction is wall time too. Date.parse matches.
          const RealDate = Date;
          const hasExplicitTZ = (str) => {
            const t = String(str).trim();
            return /^\d{4}-\d{2}-\d{2}$/.test(t) || /[Zz]\s*$/.test(t) ||
              /GMT\s*$/i.test(t) || /[+-]\d{2}:?\d{2}\s*$/.test(t) ||
              /GMT[+-]\d{2}:?\d{2}/i.test(t);
          };
          const parseAsWall = (str, parsed) => {
            if (typeof parsed !== 'number' || isNaN(parsed)) { return parsed; }
            const asUTC = RealDate.parse(str + ' GMT');
            return wallToInstant(isNaN(asUTC) ? deviceWallMs(parsed) : asUTC);
          };
          const HBDate = function () {
            const a = arguments;
            if (!new.target) { return new RealDate().toString(); }
            const nt = new.target;
            if (a.length === 0) { return Reflect.construct(RealDate, [], nt); }
            if (a.length === 1) {
              const v = a[0];
              if (typeof v === 'string') {
                const p = RealDate.parse(v);
                return Reflect.construct(RealDate, [hasExplicitTZ(v) ? p : parseAsWall(v, p)], nt);
              }
              return Reflect.construct(RealDate, [v], nt);
            }
            const wall = RealDate.UTC(a[0], a[1] || 0, a[2] === undefined ? 1 : a[2],
              a[3] || 0, a[4] || 0, a[5] || 0, a[6] || 0);
            return Reflect.construct(RealDate, [wallToInstant(wall)], nt);
          };
          HBDate.prototype = RealDate.prototype;
          HBDate.now = RealDate.now;
          HBDate.UTC = RealDate.UTC;
          HBDate.parse = shield(function (str) {
            const p = RealDate.parse(str);
            if (typeof str !== 'string' || hasExplicitTZ(str)) { return p; }
            return parseAsWall(str, p);
          }, 'parse', 1);
          try {
            Object.defineProperty(HBDate, Symbol.hasInstance, {
              value: function (x) { return x instanceof RealDate; }, configurable: true
            });
          } catch (e) {}
          shield(HBDate, 'Date', 7);
          try { RealDate.prototype.constructor = HBDate; } catch (e) {}
          try { window.Date = HBDate; } catch (e) {}
        } catch (e) {}
        const patchGL = (proto) => {
          if (!proto) { return; }
          const orig = proto.getParameter;
          proto.getParameter = shield(function (p) {
            if (p === 37445) { return __GLV__; }
            if (p === 37446) { return __GLR__; }
            return orig.call(this, p);
          }, 'getParameter', 1);
        };
        try { patchGL(WebGLRenderingContext.prototype); } catch (e) {}
        try { patchGL(WebGL2RenderingContext.prototype); } catch (e) {}
        // Speech voices follow the profile language and, like real
        // Safari, arrive asynchronously: the first getVoices() call is
        // empty, then voiceschanged fires. Entries are the device's
        // REAL voice objects whenever one matches the curated
        // per-language list (v3.0's approach: real objects pass
        // instanceof checks that synthetic literals fail); unmatched
        // entries fall back to literals.
        try {
          const VOICES = {
            'ja-JP': [['Kyoko', 'ja-JP'], ['Otoya', 'ja-JP']],
            'en-US': [['Samantha', 'en-US'], ['Aaron', 'en-US'], ['Nicky', 'en-US']],
            'en-GB': [['Daniel', 'en-GB'], ['Kate', 'en-GB']],
            'en-CA': [['Samantha', 'en-US']],
            'en-SG': [['Samantha', 'en-US']],
            'es-MX': [['Paulina', 'es-MX'], ['Juan', 'es-MX']],
            'zh-CN': [['Ting-Ting', 'zh-CN'], ['Mei-Jia', 'zh-CN']],
            'zh-TW': [['Mei-Jia', 'zh-TW']],
            'ko-KR': [['Yuna', 'ko-KR']],
            'de-DE': [['Anna', 'de-DE']],
            'fr-FR': [['Thomas', 'fr-FR'], ['Amelie', 'fr-FR']]
          };
          const curated = VOICES[__LANG__] || VOICES['en-US'];
          if (window.speechSynthesis) {
            const origGetVoices = speechSynthesis.getVoices.bind(speechSynthesis);
            const buildList = () => {
              let real = [];
              try { real = origGetVoices() || []; } catch (e) {}
              return curated.map(function (v, i) {
                const found = real.find((r) => (r.voiceURI || '').indexOf(v[0]) !== -1 || r.name === v[0]);
                return found || { name: v[0], lang: v[1], voiceURI: v[0], localService: true, default: i === 0 };
              });
            };
            let voicesReady = false;
            speechSynthesis.getVoices = shield(function () {
              return voicesReady ? buildList() : [];
            }, 'getVoices', 0);
            setTimeout(() => {
              voicesReady = true;
              try { speechSynthesis.dispatchEvent(new Event('voiceschanged')); } catch (e) {}
            }, 80);
          }
        } catch (e) {}
        // Media devices: the fixed label-less set an iPhone shows before
        // any permission grant, with per-profile group ids from a
        // dedicated seed stream (stable, call-order independent).
        try {
          if (navigator.mediaDevices && navigator.mediaDevices.enumerateDevices) {
            const devRand = prng(((__SEED__ >>> 0) ^ 0x85ebca6b) >>> 0);
            const gid = function () { return Math.floor(devRand() * 0xffffffff).toString(16).padStart(8, '0'); };
            const gA = gid(), gV = gid();
            const devices = [
              { deviceId: '', kind: 'audioinput', label: '', groupId: gA },
              { deviceId: '', kind: 'videoinput', label: '', groupId: gV },
              { deviceId: '', kind: 'videoinput', label: '', groupId: gV },
              { deviceId: '', kind: 'audiooutput', label: '', groupId: gA }
            ];
            navigator.mediaDevices.enumerateDevices = shield(function () {
              return Promise.resolve(devices.map(function (d) {
                return { deviceId: d.deviceId, kind: d.kind, label: d.label, groupId: d.groupId, toJSON: function () { return d; } };
              }));
            }, 'enumerateDevices', 0);
          }
        } catch (e) {}
        // Form-submit capture: the fields are posted STRAIGHT to the
        // native side via a script message handler and stored there.
        // Nothing is left in a page-visible global (v1/v2 kept them in
        // window.__hbForm, passwords included, readable by any script).
        try {
          const postSnapshot = function (form, submitter) {
            try {
              const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.hbForm;
              if (!handler) { return; }
              const fd = new FormData(form);
              const fields = [];
              let hasFile = false;
              fd.forEach(function (v, k) {
                if (typeof v === 'string') { fields.push([k, v]); } else { hasFile = true; }
              });
              if (submitter && submitter.name) {
                fields.push([submitter.name, submitter.value || '']);
              }
              handler.postMessage(JSON.stringify({
                action: form.action || '',
                enctype: form.enctype || 'application/x-www-form-urlencoded',
                hasFile: hasFile,
                fields: fields,
                ts: Date.now()
              }));
            } catch (e) {}
          };
          document.addEventListener('submit', function (ev) {
            postSnapshot(ev.target, ev.submitter || null);
          }, true);
          const origSubmit = HTMLFormElement.prototype.submit;
          HTMLFormElement.prototype.submit = shield(function () {
            postSnapshot(this, null);
            return origSubmit.call(this);
          }, 'submit', 0);
          const origRS = HTMLFormElement.prototype.requestSubmit;
          if (origRS) {
            HTMLFormElement.prototype.requestSubmit = shield(function (submitter) {
              postSnapshot(this, submitter || null);
              return origRS.call(this, submitter);
            }, 'requestSubmit', 0);
          }
        } catch (e) {}
        // Storage quota (Octo spoofs it from config; the value follows
        // v3.0's fixed 2 GiB): report a plausible quota, keep real usage.
        try {
          if (window.StorageManager && StorageManager.prototype && navigator.storage) {
            const origEstimate = StorageManager.prototype.estimate;
            if (origEstimate) {
              StorageManager.prototype.estimate = shield(function () {
                const r = origEstimate.call(this);
                return (r && r.then) ? r.then((o) => ({ quota: CFG.storageQuota, usage: o ? o.usage : 0 })) : r;
              }, 'estimate', 0);
            }
          }
        } catch (e) {}
        // Storage preload (from v3.0): a brand-new profile's storage is
        // empty on every origin, which itself looks synthetic; seed one
        // generic key when storage is completely empty.
        try {
          const seedStorage = (storage, data) => {
            try {
              if (!storage || storage.length !== 0) { return; }
              for (const k of Object.keys(data)) { storage.setItem(k, data[k]); }
            } catch (e) {}
          };
          seedStorage(window.localStorage, { '__octo': '{"visibility":"visible"}' });
          seedStorage(window.sessionStorage, {});
        } catch (e) {}
        // WebRTC modes (Octo's three choices):
        //  - "altered": every JS-visible public address (ICE candidates,
        //    SDP in offers/answers and all three local-description
        //    getters, getStats) is rewritten to the profile's exit IP.
        //    Platform limit: WKWebView's actual WebRTC UDP traffic does
        //    not traverse the HTTP/SOCKS proxy configuration on iOS.
        //  - "disabled": the API is removed entirely.
        //  - "real": untouched.
        try {
          const rtcMode = __RTCMODE__;
          const exitIP = __EXITIP__;
          const blockRTC = function () {
            try { def(window, 'RTCPeerConnection', undefined); } catch (e) {}
            try { def(window, 'webkitRTCPeerConnection', undefined); } catch (e) {}
            try { def(window, 'RTCDataChannel', undefined); } catch (e) {}
          };
          if (rtcMode === 'disabled') {
            blockRTC();
          } else if (rtcMode === 'altered') {
            const OrigRTC = window.RTCPeerConnection || window.webkitRTCPeerConnection;
            if (!OrigRTC || !exitIP) {
              blockRTC();
            } else {
              const isPrivateIP = function (ip) {
                return /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.|0\.|169\.254\.|::1|fe80:)/.test(ip) || ip.indexOf('.local') >= 0;
              };
              const fixIP = function (ip) {
                if (!ip || isPrivateIP(ip) || ip === exitIP) { return ip; }
                return exitIP;
              };
              const fixCand = function (st) {
                const p = String(st).split(' ');
                if (p.length > 4) { p[4] = fixIP(p[4]); }
                return p.join(' ');
              };
              const fixSDP = function (sdp) {
                if (!sdp) { return sdp; }
                return sdp.replace(/a=candidate:[^\r\n]+/g, function (line) { return fixCand(line); });
              };
              const WrappedRTC = function () {
                const pc = new (Function.prototype.bind.apply(OrigRTC, [null].concat(Array.prototype.slice.call(arguments))))();
                const wrapEvent = function (e) {
                  try {
                    if (e && e.candidate && e.candidate.candidate) {
                      const fixed = fixCand(e.candidate.candidate);
                      if (fixed !== e.candidate.candidate) {
                        let cand = null;
                        try {
                          cand = new RTCIceCandidate({ candidate: fixed, sdpMid: e.candidate.sdpMid, sdpMLineIndex: e.candidate.sdpMLineIndex });
                        } catch (err) {
                          cand = { candidate: fixed, sdpMid: e.candidate.sdpMid, sdpMLineIndex: e.candidate.sdpMLineIndex };
                        }
                        return { candidate: cand, type: 'icecandidate' };
                      }
                    }
                  } catch (err) {}
                  return e;
                };
                try {
                  const origAdd = pc.addEventListener.bind(pc);
                  const origRemove = pc.removeEventListener.bind(pc);
                  const wrappedListeners = new Map();
                  pc.addEventListener = function (type, cb, opts) {
                    if (type === 'icecandidate' && cb) {
                      const wrapped = function (e) { cb(wrapEvent(e)); };
                      wrappedListeners.set(cb, wrapped);
                      return origAdd(type, wrapped, opts);
                    }
                    return origAdd(type, cb, opts);
                  };
                  pc.removeEventListener = function (type, cb, opts) {
                    if (type === 'icecandidate' && cb && wrappedListeners.has(cb)) {
                      const wrapped = wrappedListeners.get(cb);
                      wrappedListeners.delete(cb);
                      return origRemove(type, wrapped, opts);
                    }
                    return origRemove(type, cb, opts);
                  };
                  let ocFn = null, ocWrapped = null;
                  Object.defineProperty(pc, 'onicecandidate', {
                    configurable: true,
                    get: function () { return ocFn; },
                    set: function (fn) {
                      if (ocWrapped) { try { origRemove('icecandidate', ocWrapped); } catch (e) {} ocWrapped = null; }
                      ocFn = fn;
                      if (fn) { ocWrapped = function (e) { fn(wrapEvent(e)); }; origAdd('icecandidate', ocWrapped); }
                    }
                  });
                } catch (e) {}
                try {
                  const mungeDesc = function (d) {
                    if (d && d.sdp) { return { type: d.type, sdp: fixSDP(d.sdp) }; }
                    return d;
                  };
                  const origOffer = pc.createOffer.bind(pc);
                  pc.createOffer = shield(function () {
                    const r = origOffer.apply(null, arguments);
                    return (r && r.then) ? r.then(mungeDesc) : r;
                  }, 'createOffer', 0);
                  const origAnswer = pc.createAnswer.bind(pc);
                  pc.createAnswer = shield(function () {
                    const r = origAnswer.apply(null, arguments);
                    return (r && r.then) ? r.then(mungeDesc) : r;
                  }, 'createAnswer', 0);
                  for (const descName of ['localDescription', 'currentLocalDescription', 'pendingLocalDescription']) {
                    try {
                      const desc = Object.getOwnPropertyDescriptor(OrigRTC.prototype, descName);
                      if (desc && desc.get) {
                        Object.defineProperty(pc, descName, {
                          configurable: true,
                          get: function () {
                            const ld = desc.get.call(pc);
                            return ld ? mungeDesc(ld) : ld;
                          }
                        });
                      }
                    } catch (e) {}
                  }
                } catch (e) {}
                try {
                  const origStats = pc.getStats.bind(pc);
                  pc.getStats = shield(function () {
                    const r = origStats.apply(null, arguments);
                    if (r && r.then) {
                      return r.then(function (report) {
                        try {
                          report.forEach(function (stat) {
                            if (stat && typeof stat === 'object') {
                              if (stat.ip) { stat.ip = fixIP(stat.ip); }
                              if (stat.address) { stat.address = fixIP(stat.address); }
                            }
                          });
                        } catch (e) {}
                        return report;
                      });
                    }
                    return r;
                  }, 'getStats', 0);
                } catch (e) {}
                return pc;
              };
              WrappedRTC.prototype = OrigRTC.prototype;
              try { def(window, 'RTCPeerConnection', shield(WrappedRTC, 'RTCPeerConnection')); } catch (e) {}
              try { def(window, 'webkitRTCPeerConnection', shield(WrappedRTC, 'RTCPeerConnection')); } catch (e) {}
            }
          }
        } catch (e) {}
        // Motion/orientation sensors carry this physical phone's real
        // calibration fingerprint: never reported. Listeners are
        // swallowed, on* handlers pinned to null, permission denied.
        try {
          const origWinAdd = window.addEventListener;
          if (typeof origWinAdd === 'function') {
            window.addEventListener = shield(function (type, listener, options) {
              if (type === 'devicemotion' || type === 'deviceorientation' || type === 'deviceorientationabsolute') { return; }
              return origWinAdd.call(window, type, listener, options);
            }, 'addEventListener', 2);
          }
          for (const prop of ['ondevicemotion', 'ondeviceorientation']) {
            try {
              Object.defineProperty(window, prop, { get: () => null, set: () => {}, configurable: true });
            } catch (e) {}
          }
          if (window.DeviceMotionEvent && DeviceMotionEvent.requestPermission) {
            DeviceMotionEvent.requestPermission = shield(function () { return Promise.resolve('denied'); }, 'requestPermission', 0);
          }
          if (window.DeviceOrientationEvent && DeviceOrientationEvent.requestPermission) {
            DeviceOrientationEvent.requestPermission = shield(function () { return Promise.resolve('denied'); }, 'requestPermission', 0);
          }
        } catch (e) {}
        // Geolocation NEVER comes from the phone's real GPS: with
        // exit-IP coordinates, report the exit city (seeded jitter,
        // stable per profile); without them, deny like a refused
        // permission.
        try {
          const geoError = { code: 1, message: 'User denied Geolocation', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 };
          let watchSeq = 0;
          const liveWatches = new Set();
          if (__HASGEO__) {
            const jLat = __GEOLAT__ + (rand() - 0.5) * 0.04;
            const jLon = __GEOLON__ + (rand() - 0.5) * 0.04;
            const fakePos = () => ({
              coords: { latitude: jLat, longitude: jLon, accuracy: 80, altitude: null, altitudeAccuracy: null, heading: null, speed: null },
              timestamp: Date.now()
            });
            const geo = {
              getCurrentPosition: function (success, error, options) { setTimeout(() => { try { success(fakePos()); } catch (e) {} }, 10); },
              watchPosition: function (success, error, options) {
                const id = ++watchSeq;
                liveWatches.add(id);
                setTimeout(() => { if (liveWatches.has(id)) { try { success(fakePos()); } catch (e) {} } }, 10);
                return id;
              },
              clearWatch: function (id) { liveWatches.delete(id); }
            };
            def(navigator, 'geolocation', geo);
            try {
              const origQuery = navigator.permissions && navigator.permissions.query;
              if (origQuery) {
                navigator.permissions.query = shield(function (desc) {
                  if (desc && desc.name === 'geolocation') {
                    return Promise.resolve({ state: 'granted', onchange: null, addEventListener: function () {}, removeEventListener: function () {} });
                  }
                  return origQuery.call(navigator.permissions, desc);
                }, 'query', 1);
              }
            } catch (e) {}
          } else {
            const geo = {
              getCurrentPosition: function (success, error, options) { if (error) { setTimeout(() => { try { error(geoError); } catch (e) {} }, 10); } },
              watchPosition: function (success, error, options) {
                const id = ++watchSeq;
                if (error) { setTimeout(() => { try { error(geoError); } catch (e) {} }, 10); }
                return id;
              },
              clearWatch: function (id) {}
            };
            def(navigator, 'geolocation', geo);
          }
        } catch (e) {}
        // ---- Web Worker coverage (Octo's architecture) ----
        // WKUserScript cannot reach workers, so — exactly like Octo —
        // the Blob and Worker constructors are wrapped: worker code
        // gets a bootstrap prepended (profile config + a worker-scoped
        // fingerprint core), blob workers via a synchronous XHR read
        // of the blob, URL workers via an importScripts / await import
        // tail, with location re-pointed at the original URL. A CSP
        // probe runs first: where blob workers are forbidden the
        // interception disables itself and workers run untouched
        // rather than breaking the page. Every failure falls back to
        // constructing the original worker.
        try {
          if (window.Worker && window.Blob && window.URL && URL.createObjectURL) {
            const BOOT_MARK = '__hbWorkerBootstrap';
            const WORKER_CORE = `(function () {
    try {
    var C = globalThis.__HB_CONFIG || {};
    try { delete globalThis.__HB_CONFIG; } catch (e) {}
    var reg = new WeakMap();
    var origFnToString = Function.prototype.toString;
    function sh(fn, name, arity) {
      try { reg.set(fn, 'function ' + name + '() { [native code] }'); } catch (e) {}
      try { Object.defineProperty(fn, 'name', { value: name, configurable: true }); } catch (e) {}
      if (typeof arity === 'number') { try { Object.defineProperty(fn, 'length', { value: arity, configurable: true }); } catch (e) {} }
      return fn;
    }
    try {
      var pts = function () { try { if (reg.has(this)) { return reg.get(this); } } catch (e) {} return origFnToString.call(this); };
      Function.prototype.toString = pts;
      sh(pts, 'toString', 0);
    } catch (e) {}
    function defP(proto, prop, val, copy) {
      try {
        var g = sh(function () { return copy ? val.slice() : val; }, 'get ' + prop, 0);
        Object.defineProperty(proto, prop, { get: g, configurable: true, enumerable: true });
      } catch (e) {}
    }
    try {
      var origURL = globalThis[Symbol.for('hbOriginalURL')];
      try { delete globalThis[Symbol.for('hbOriginalURL')]; } catch (e) {}
      if (typeof origURL === 'string' && typeof WorkerLocation !== 'undefined') {
        var u = new URL(origURL);
        ['href', 'pathname', 'search', 'hash', 'origin', 'protocol', 'host', 'hostname', 'port'].forEach(function (k) { defP(WorkerLocation.prototype, k, u[k]); });
      }
    } catch (e) {}
    try {
      var np = WorkerNavigator.prototype;
      if (C.language) { defP(np, 'language', C.language); }
      if (C.languages) { defP(np, 'languages', Object.freeze(C.languages.slice()), true); }
      if (C.platform) { defP(np, 'platform', C.platform); }
      if (C.hardwareConcurrency) { defP(np, 'hardwareConcurrency', C.hardwareConcurrency); }
      if (C.deviceMemory != null) { defP(np, 'deviceMemory', C.deviceMemory); }
    } catch (e) {}
    try {
      if (C.storageQuota != null && typeof StorageManager !== 'undefined' && StorageManager.prototype && typeof navigator !== 'undefined' && navigator.storage) {
        var origEst = StorageManager.prototype.estimate;
        if (origEst) {
          StorageManager.prototype.estimate = sh(function () {
            var r = origEst.call(this);
            return (r && r.then) ? r.then(function (o) { return { quota: C.storageQuota, usage: o ? o.usage : 0 }; }) : r;
          }, 'estimate', 0);
        }
      }
    } catch (e) {}
    try {
      var TZ = C.timezone;
      if (TZ) {
        var dtf = new Intl.DateTimeFormat('en-US', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' });
        var cache = new Map();
        var offMs = function (ms) {
          var key = Math.floor(ms / 1000);
          var v = cache.get(key);
          if (v !== undefined) { return v; }
          var parts = dtf.formatToParts(new Date(ms));
          var p = {};
          for (var i = 0; i < parts.length; i++) { p[parts[i].type] = parts[i].value; }
          v = Date.UTC(+p.year, +p.month - 1, +p.day, (+p.hour) % 24, +p.minute, +p.second) - key * 1000;
          if (cache.size > 512) { cache.clear(); }
          cache.set(key, v);
          return v;
        };
        var wallToInstant = function (w) { if (!isFinite(w)) { return w; } var t = w - offMs(w); t = w - offMs(t); return t; };
        var RealDate = Date;
        var oG = { getFullYear: RealDate.prototype.getFullYear, getMonth: RealDate.prototype.getMonth, getDate: RealDate.prototype.getDate, getHours: RealDate.prototype.getHours, getMinutes: RealDate.prototype.getMinutes, getSeconds: RealDate.prototype.getSeconds, getMilliseconds: RealDate.prototype.getMilliseconds };
        var deviceWall = function (ms) { var d = new RealDate(ms); return RealDate.UTC(oG.getFullYear.call(d), oG.getMonth.call(d), oG.getDate.call(d), oG.getHours.call(d), oG.getMinutes.call(d), oG.getSeconds.call(d), oG.getMilliseconds.call(d)); };
        var hasTZ = function (str) { var t = String(str).trim(); return /^\\d{4}-\\d{2}-\\d{2}$/.test(t) || /[Zz]\\s*$/.test(t) || /GMT\\s*$/i.test(t) || /[+-]\\d{2}:?\\d{2}\\s*$/.test(t) || /GMT[+-]\\d{2}:?\\d{2}/i.test(t); };
        var parseWall = function (str, parsed) { if (typeof parsed !== 'number' || isNaN(parsed)) { return parsed; } var u2 = RealDate.parse(str + ' GMT'); return wallToInstant(isNaN(u2) ? deviceWall(parsed) : u2); };
        RealDate.prototype.getTimezoneOffset = sh(function () { return -Math.round(offMs(this.getTime()) / 60000); }, 'getTimezoneOffset', 0);
        var shifted = function (d) { return new RealDate(d.getTime() + offMs(d.getTime())); };
        var pd = function (name, fn, arity) { try { RealDate.prototype[name] = sh(fn, name, arity); } catch (e) {} };
        pd('getFullYear', function () { return shifted(this).getUTCFullYear(); }, 0);
        pd('getMonth', function () { return shifted(this).getUTCMonth(); }, 0);
        pd('getDate', function () { return shifted(this).getUTCDate(); }, 0);
        pd('getDay', function () { return shifted(this).getUTCDay(); }, 0);
        pd('getHours', function () { return shifted(this).getUTCHours(); }, 0);
        pd('getMinutes', function () { return shifted(this).getUTCMinutes(); }, 0);
        pd('getSeconds', function () { return shifted(this).getUTCSeconds(); }, 0);
        pd('getMilliseconds', function () { return shifted(this).getUTCMilliseconds(); }, 0);
        var mkSetter = function (utcName) { return function () { var d = shifted(this); d[utcName].apply(d, arguments); var t = d.getTime() - offMs(d.getTime()); t = d.getTime() - offMs(t); this.setTime(t); return t; }; };
        pd('setFullYear', mkSetter('setUTCFullYear'), 1);
        pd('setMonth', mkSetter('setUTCMonth'), 1);
        pd('setDate', mkSetter('setUTCDate'), 1);
        pd('setHours', mkSetter('setUTCHours'), 1);
        pd('setMinutes', mkSetter('setUTCMinutes'), 1);
        pd('setSeconds', mkSetter('setUTCSeconds'), 1);
        pd('setMilliseconds', mkSetter('setUTCMilliseconds'), 1);
        var DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
        var MONS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
        var pad2 = function (n) { return String(n).padStart(2, '0'); };
        var gmtStr = function (ms) { var off = offMs(ms); var sign = off < 0 ? '-' : '+'; var a = Math.abs(off); return 'GMT' + sign + pad2(Math.floor(a / 3600000)) + pad2(Math.round((a % 3600000) / 60000)); };
        var tzName = function (ms) { try { var f = new Intl.DateTimeFormat(C.language || 'en-US', { timeZone: TZ, timeZoneName: 'long' }); var ps = f.formatToParts(new RealDate(ms)); for (var i = 0; i < ps.length; i++) { if (ps[i].type === 'timeZoneName') { return ps[i].value; } } } catch (e) {} return TZ; };
        var dCore = function (d) { var s2 = shifted(d); return DAYS[s2.getUTCDay()] + ' ' + MONS[s2.getUTCMonth()] + ' ' + pad2(s2.getUTCDate()) + ' ' + s2.getUTCFullYear(); };
        var tCore = function (d) { var s2 = shifted(d); return pad2(s2.getUTCHours()) + ':' + pad2(s2.getUTCMinutes()) + ':' + pad2(s2.getUTCSeconds()); };
        pd('toString', function () { if (isNaN(this.getTime())) { return 'Invalid Date'; } return dCore(this) + ' ' + tCore(this) + ' ' + gmtStr(this.getTime()) + ' (' + tzName(this.getTime()) + ')'; }, 0);
        pd('toDateString', function () { if (isNaN(this.getTime())) { return 'Invalid Date'; } return dCore(this); }, 0);
        pd('toTimeString', function () { if (isNaN(this.getTime())) { return 'Invalid Date'; } return tCore(this) + ' ' + gmtStr(this.getTime()) + ' (' + tzName(this.getTime()) + ')'; }, 0);
        var OrigDTF = Intl.DateTimeFormat;
        var WDTF = function (locales, options) { var o2 = (options && options.timeZone) ? options : Object.assign({}, options || {}, { timeZone: TZ }); return new OrigDTF(locales, o2); };
        WDTF.prototype = OrigDTF.prototype;
        try { WDTF.supportedLocalesOf = OrigDTF.supportedLocalesOf.bind(OrigDTF); } catch (e) {}
        Intl.DateTimeFormat = sh(WDTF, 'DateTimeFormat', 0);
        var WDate = function () {
          var a = arguments;
          if (!new.target) { return new RealDate().toString(); }
          var nt = new.target;
          if (a.length === 0) { return Reflect.construct(RealDate, [], nt); }
          if (a.length === 1) {
            var v = a[0];
            if (typeof v === 'string') { var p = RealDate.parse(v); return Reflect.construct(RealDate, [hasTZ(v) ? p : parseWall(v, p)], nt); }
            return Reflect.construct(RealDate, [v], nt);
          }
          var wall = RealDate.UTC(a[0], a[1] || 0, a[2] === undefined ? 1 : a[2], a[3] || 0, a[4] || 0, a[5] || 0, a[6] || 0);
          return Reflect.construct(RealDate, [wallToInstant(wall)], nt);
        };
        WDate.prototype = RealDate.prototype;
        WDate.now = RealDate.now;
        WDate.UTC = RealDate.UTC;
        WDate.parse = sh(function (str) { var p = RealDate.parse(str); if (typeof str !== 'string' || hasTZ(str)) { return p; } return parseWall(str, p); }, 'parse', 1);
        try { Object.defineProperty(WDate, Symbol.hasInstance, { value: function (x) { return x instanceof RealDate; }, configurable: true }); } catch (e) {}
        sh(WDate, 'Date', 7);
        try { RealDate.prototype.constructor = WDate; } catch (e) {}
        try { globalThis.Date = WDate; } catch (e) {}
      }
    } catch (e) {}
    } catch (e) {}
    })();`;
            const makeBootstrap = (origURL) =>
              '/*' + BOOT_MARK + '*/globalThis.__HB_CONFIG=' + JSON.stringify(CFG) + ';' +
              (origURL ? 'try{Object.defineProperty(globalThis,Symbol.for("hbOriginalURL"),{value:' + JSON.stringify(origURL) + ',enumerable:false,configurable:true,writable:false});}catch(e){}' : '') +
              'if(typeof WorkerGlobalScope!=="undefined"){' + WORKER_CORE + '}';
            const OrigBlob = window.Blob;
            const OrigWorker = window.Worker;
            let cspState = 'pending';
            let probeStarted = false;
            const startProbe = () => {
              if (probeStarted) { return; }
              probeStarted = true;
              try {
                document.addEventListener('securitypolicyviolation', (e) => {
                  try {
                    if (!e || e.disposition !== 'enforce') { return; }
                    const d = e.violatedDirective || '';
                    const b = e.blockedURI || '';
                    const hit = d.indexOf('worker-src') === 0 || d.indexOf('child-src') === 0 || d.indexOf('default-src') === 0 || d.indexOf('script-src') === 0;
                    if (hit && (b === 'blob' || b.indexOf('blob:') === 0)) { cspState = 'blocked'; }
                  } catch (err) {}
                });
              } catch (e) {}
              try {
                const token = '__hbCspProbe_' + Math.random().toString(36).slice(2);
                const blob = new OrigBlob(['postMessage(' + JSON.stringify(token) + ')'], { type: 'application/javascript' });
                const url = URL.createObjectURL(blob);
                const w = new OrigWorker(url);
                const done = (state) => {
                  if (cspState !== 'pending') { return; }
                  cspState = state;
                  try { w.terminate(); } catch (e) {}
                  try { URL.revokeObjectURL(url); } catch (e) {}
                };
                w.onmessage = (ev) => { if (ev.data === token) { done('allowed'); } };
                w.onerror = () => done('blocked');
                setTimeout(() => done('blocked'), 100);
              } catch (e) { cspState = 'blocked'; }
            };
            const WrappedBlob = function (parts, options) {
              try {
                if (parts && parts.length > 0) {
                  const type = options ? String(options.type || '').toLowerCase() : '';
                  const first = typeof parts[0] === 'string' ? parts[0] : '';
                  if ((type === 'text/javascript' || type === 'application/javascript') && first.indexOf(BOOT_MARK) === -1) {
                    const np = [makeBootstrap(null) + ';\n'].concat(Array.prototype.slice.call(parts));
                    return Reflect.construct(OrigBlob, [np, options], new.target);
                  }
                }
              } catch (e) {}
              return Reflect.construct(OrigBlob, [parts, options], new.target);
            };
            WrappedBlob.prototype = OrigBlob.prototype;
            window.Blob = shield(WrappedBlob, 'Blob', 2);
            const WrappedWorker = function (url, options) {
              startProbe();
              try {
                if (cspState !== 'allowed') { return Reflect.construct(OrigWorker, [url, options], new.target); }
                const isModule = !!(options && options.type === 'module');
                const href = url instanceof URL ? url.href : String(url);
                if (href.indexOf('blob:') === 0) {
                  try {
                    const xhr = new XMLHttpRequest();
                    xhr.open('GET', href, false);
                    xhr.send();
                    if (xhr.status === 200 && xhr.responseText.indexOf(BOOT_MARK) === -1) {
                      const src = makeBootstrap(null) + ';\n' + xhr.responseText;
                      const b = new OrigBlob([src], { type: 'application/javascript' });
                      return Reflect.construct(OrigWorker, [URL.createObjectURL(b), options], new.target);
                    }
                  } catch (e) {}
                  return Reflect.construct(OrigWorker, [url, options], new.target);
                }
                const abs = new URL(href, location.href).href;
                const tail = isModule ? ';\nawait import(' + JSON.stringify(abs) + ');' : ';\nimportScripts(' + JSON.stringify(abs) + ');';
                const b = new OrigBlob([makeBootstrap(abs) + tail], { type: 'application/javascript' });
                return Reflect.construct(OrigWorker, [URL.createObjectURL(b), options], new.target);
              } catch (e) {
                return Reflect.construct(OrigWorker, [url, options], new.target);
              }
            };
            WrappedWorker.prototype = OrigWorker.prototype;
            window.Worker = shield(WrappedWorker, 'Worker', 1);
          }
        } catch (e) {}
      } catch (e) {}
    })();
    """#
}
