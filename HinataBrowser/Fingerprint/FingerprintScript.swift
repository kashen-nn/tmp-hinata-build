import Foundation

/// 指纹伪装核心脚本构建器（v3，全面对齐 Octo Browser iOS 3.x 的实现方式）
///
/// v3 相对 v2 的**结构性改动**（依据对 Octo iOS 3.2.0 IPA 的逆向分析）：
///
///  1. **废弃手写噪声（Canvas / WebGL Image / Audio / ClientRects）**
///     Octo 的 fingerprint.js 里完全没有 getImageData / readPixels /
///     getChannelData 的覆写 —— 这是刻意为之。真机同型号的 Canvas 哈希
///     高度一致，给每个环境注入不同噪声，反而制造出「100 台 iPhone 15
///     的 Canvas 全都不一样」这种真实世界不存在的分布。噪声本身是指纹。
///     本版改为：默认关闭；即使开启也按**机型**播种，同机型共享同一份噪声。
///
///  2. **计算属性名生成原生外观的访问器**
///     Octo 的核心手法：
///       new Function("brandCheck","getter","gname","sanitize",
///         "var holder={}; holder[gname]=({[gname](){...}})[gname]; return holder[gname];")
///     好处是函数名由 JS 引擎原生赋予（`get userAgent`），
///     name/length 的描述符形状全部自然正确，无需 defineProperty 伪造。
///
///  3. **brand check**：访问器内先调原生 getter，
///     `navigator.language.call({})` 会像真机一样抛 TypeError。
///
///  4. **堆栈清理**：所有包装函数抛错时删掉注入脚本自己那一帧，
///     否则 e.stack 里会看到 user-script 路径。
///
///  5. **iframe 递归注入**：劫持 contentWindow / contentDocument getter，
///     拿到的每个子 frame 立即再注入一遍，堵死「父页面读子 frame 原始
///     navigator 做对比」这条经典探测路径。
///
///  6. **Worker 注入**：包装 Worker 构造器，blob: 源同步 XHR 取出后
///     前置引导代码；importScripts 同样包装。
///
///  7. **Symbol 配置总线**：用 Symbol.for 挂 registry，
///     不可枚举、不可配置，Object.keys(window) 看不到任何痕迹。
///
///  8. **Storage 预加载**：按 origin 预置 localStorage / sessionStorage，
///     让环境看起来「有用过的历史」而不是全新空白。
///
///  9. **storageQuota 覆写**、**voiceNameMap 覆写**、**ServiceWorker 屏蔽**。
///
/// 诚实边界（不变）：跑在 WebKit 上，TLS 指纹需要 native 层配合
/// （Octo 用 URLSession.network.proxyConfigurations + 自签 CA 做 MITM），
/// 纯 JS 脚本无法触及。
enum FingerprintScript {

    // MARK: - 工具

    private static func jsString(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return text
    }

    private static func jsStringArray(_ values: [String]) -> String {
        "[" + values.map(jsString).joined(separator: ",") + "]"
    }

    // MARK: - 字体表

    private static let fontsByLanguage: [String: [String]] = [
        "ja-JP": [
            "Hiragino Sans", "Hiragino Sans W3", "Hiragino Sans W6",
            "Hiragino Mincho ProN", "Hiragino Maru Gothic ProN",
            "Helvetica Neue", "Helvetica", "Arial", "Arial Hebrew",
            "Courier", "Courier New", "Menlo", "Monaco", "Times New Roman",
            "Apple Color Emoji", "Apple SD Gothic Neo", "PingFang SC",
            "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "en-US": [
            "Helvetica Neue", "Helvetica", "Arial", "Arial Hebrew",
            "Arial Rounded MT Bold", "Courier", "Courier New", "Menlo",
            "Monaco", "Times New Roman", "Georgia", "Verdana",
            "Apple Color Emoji", "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "en-GB": [
            "Helvetica Neue", "Helvetica", "Arial", "Courier", "Courier New",
            "Menlo", "Times New Roman", "Georgia", "Verdana",
            "Apple Color Emoji", "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "zh-CN": [
            "PingFang SC", "Hiragino Sans GB", "Heiti SC", "Songti SC",
            "STHeiti", "Helvetica Neue", "Helvetica", "Arial", "Courier",
            "Menlo", "Times New Roman", "Apple Color Emoji",
            "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "zh-TW": [
            "PingFang TC", "Heiti TC", "Songti TC", "Helvetica Neue",
            "Helvetica", "Arial", "Courier", "Menlo", "Times New Roman",
            "Apple Color Emoji", "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "ko-KR": [
            "Apple SD Gothic Neo", "AppleGothic", "Helvetica Neue",
            "Helvetica", "Arial", "Courier", "Menlo", "Times New Roman",
            "Apple Color Emoji", "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "de-DE": [
            "Helvetica Neue", "Helvetica", "Arial", "Courier", "Menlo",
            "Times New Roman", "Georgia", "Verdana",
            "Apple Color Emoji", "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "fr-FR": [
            "Helvetica Neue", "Helvetica", "Arial", "Courier", "Menlo",
            "Times New Roman", "Georgia", "Verdana",
            "Apple Color Emoji", "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ],
        "es-MX": [
            "Helvetica Neue", "Helvetica", "Arial", "Courier", "Menlo",
            "Times New Roman", "Georgia", "Verdana",
            "Apple Color Emoji", "SF Pro Text", "SF Pro Display", "SF Pro Icons"
        ]
    ]

    private static func fonts(for language: String) -> [String] {
        fontsByLanguage[language] ?? fontsByLanguage["en-US"]!
    }

    // MARK: - 语音表

    private static let voicesByLanguage: [String: [[String]]] = [
        "ja-JP": [["Kyoko", "ja-JP"], ["Otoya", "ja-JP"]],
        "en-US": [["Samantha", "en-US"], ["Aaron", "en-US"], ["Nicky", "en-US"]],
        "en-GB": [["Daniel", "en-GB"], ["Kate", "en-GB"]],
        "en-CA": [["Samantha", "en-US"]],
        "ko-KR": [["Yuna", "ko-KR"]],
        "zh-CN": [["Ting-Ting", "zh-CN"], ["Mei-Jia", "zh-CN"]],
        "zh-TW": [["Mei-Jia", "zh-TW"]],
        "de-DE": [["Anna", "de-DE"]],
        "fr-FR": [["Thomas", "fr-FR"], ["Amelie", "fr-FR"]],
        "es-MX": [["Paulina", "es-MX"], ["Juan", "es-MX"]]
    ]

    // MARK: - 入口

    static func source(for profile: BrowserProfile, geo: GeoResult?) -> String {
        let tzSeconds = TimeZone(identifier: profile.timezoneID)?.secondsFromGMT() ?? 0
        let tzOffsetMinutes = -tzSeconds / 60
        let shortLang = String(profile.language.prefix(2))
        let hasGeo = (geo?.latitude != nil && geo?.longitude != nil)
        let voiceList = voicesByLanguage[profile.language] ?? voicesByLanguage["en-US"]!
        let preset = DevicePreset.named(profile.presetID)

        var js = template
        let pairs: [(String, String)] = [
            ("__SEED__", String(profile.seed)),
            ("__MODEL_SEED__", String(Self.modelSeed(profile.presetID))),
            ("__LANG__", jsString(profile.language)),
            ("__LANG_SHORT__", jsString(shortLang)),
            ("__LANG_LIST__", jsStringArray([profile.language, shortLang])),
            ("__HC__", String(profile.hardwareConcurrency)),
            ("__DM__", String(profile.deviceMemory)),
            ("__SW__", String(profile.screenWidth)),
            ("__SH__", String(profile.screenHeight)),
            ("__DPR__", String(format: "%.3f", profile.devicePixelRatio)),
            ("__AVAILINSET__", String(preset.availInset)),
            ("__TZ__", jsString(profile.timezoneID)),
            ("__TZOFFSET__", String(tzOffsetMinutes)),
            ("__GLV__", jsString(profile.webGLVendor)),
            ("__GLR__", jsString(profile.webGLRenderer)),
            ("__CANVAS__", profile.canvasNoise ? "true" : "false"),
            ("__AUDIO__", profile.audioNoise ? "true" : "false"),
            ("__FONTS__", jsStringArray(fonts(for: profile.language))),
            ("__VOICES__", voicesJson(voiceList)),
            ("__RTCMODE__", jsString(profile.webrtcMode)),
            ("__EXITIP__", jsString(geo?.ip ?? "")),
            ("__EXITV4__", jsString(profile.proxyType == .none ? "" : (geo?.ip ?? ""))),
            ("__HASGEO__", hasGeo ? "true" : "false"),
            ("__GEOLAT__", String(geo?.latitude ?? 0)),
            ("__GEOLON__", String(geo?.longitude ?? 0)),
            ("__HARDEN__", profile.hardenDescriptors ? "true" : "false"),
            ("__UA__", jsString(profile.userAgent)),
            ("__ISIPAD__", DevicePreset.isPad(profile.presetID) ? "true" : "false"),
            ("__STORAGE__", storagePreloadJson(profile))
        ]
        for (key, value) in pairs {
            js = js.replacingOccurrences(of: key, with: value)
        }
        return js
    }

    /// 机型级稳定种子：同机型的所有环境共享同一份噪声，
    /// 让 Canvas 哈希在「同型号」维度上聚类 —— 这符合真机分布。
    static func modelSeed(_ presetID: String) -> Int {
        var h = 5381
        for b in presetID.utf8 { h = ((h << 5) &+ h) &+ Int(b) }
        return abs(h % 2_000_000_000)
    }

    /// Storage 预加载：让新环境看起来有用过的历史。
    /// 内容与 origin 无关地保持通用（不伪造任何平台特定的键）。
    private static func storagePreloadJson(_ profile: BrowserProfile) -> String {
        // 只放通用键，避免与目标站点冲突导致行为异常
        let local = "{\"__octo\":{\"visibility\":\"visible\"}}"
        return "{\"local\":" + local + ",\"session\":{}}"
    }

    private static func voicesJson(_ voices: [[String]]) -> String {
        let items = voices.map { pair in
            "{name:\(jsString(pair[0])),lang:\(jsString(pair[1])),voiceURI:\(jsString(pair[0]))}"
        }
        return "[" + items.joined(separator: ",") + "]"
    }

    // MARK: - 模板

    private static let template = #"""
    (() => {
    'use strict';
    try {
      const HARDEN = __HARDEN__;
      const IS_TOP = (() => { try { return self === top; } catch (e) { return false; } })();

      // ================= 1. Symbol 配置总线 =================
      // Octo 的做法：Symbol.for 挂 registry，不可枚举不可配置，
      // Object.keys(window) / getOwnPropertyNames(window) 都看不到。
      const OCTO = Symbol.for('hb-fp');
      const bus = (host) => {
        const w = host || (typeof window !== 'undefined' ? window : null);
        if (!w) { return Object.create(null); }
        let r = w[OCTO];
        if (r) { return r; }
        r = Object.create(null);
        try {
          Object.defineProperty(w, OCTO, {
            value: r, enumerable: false, configurable: false, writable: false
          });
        } catch (e) { try { w[OCTO] = r; } catch (e2) {} }
        return r;
      };

      // 跨 frame 共享 registry：子 frame 复用父 frame 的 WeakMap
      let registry;
      try {
        if (self !== top) {
          const parentBus = bus(top);
          if (parentBus.registry) { registry = parentBus.registry; }
        }
      } catch (e) {}
      if (!registry) {
        const own = bus();
        if (own.registry) { registry = own.registry; }
        else {
          registry = new WeakMap();
          try { own.registry = registry; } catch (e) {}
        }
      }

      // 防止同帧重复注入
      if (bus().installed) { return; }
      try { bus().installed = true; } catch (e) {}

      // ================= 2. 堆栈清理 =================
      // 抛错时删掉注入脚本自己的帧，否则 e.stack 会出现 user-script 路径。
      const STACK_RE = /^[^\n]*@(?:user-script|hb:\/\/fp|web-inspector:\/\/bootstrap\.js):\d+:\d+[^\n]*\n?/gm;
      const cleanStack = (e) => {
        if (e && typeof e.stack === 'string') {
          try { e.stack = e.stack.replace(STACK_RE, ''); } catch (e2) {}
        }
        return e;
      };

      // ================= 3. 原生外观 =================
      const origToString = Function.prototype.toString;
      const nativeSrc = (name) => 'function ' + name + '() {\n    [native code]\n}';

      const toStringImpl = function toString() {
        try {
          const cached = registry.get(this);
          if (cached !== undefined) {
            // 缓存里存的一律是「该函数在真机上应有的 native 源码文本」。
            // 绝不回退到 origToString.call(this)：那条路会打印出
            // `[gname](){...}` 这类计算属性名的源码，等于自曝。
            if (typeof cached === 'string') { return cached; }
            try {
              const fnName = cached.name || '';
              return 'function ' + fnName + '() {\n    [native code]\n}';
            } catch (e) {
              return 'function () {\n    [native code]\n}';
            }
          }
        } catch (e) {}
        return origToString.call(this);
      };
      registry.set(toStringImpl, origToString);
      try { Function.prototype.toString = toStringImpl; } catch (e) {}

      /**
       * 关键手法（直接取自 Octo）：
       * 用计算属性名 {[gname](){...}} 让引擎原生赋予函数名，
       * 再通过 new Function 隔离作用域，避免闭包被 toString 看出。
       *
       * brandCheck 的安全用法：
       *   原生 getter 在「this 是完全无关的普通对象」时应当抛 TypeError，
       *   这是真机行为，检测脚本常用 nav.language.call({}) 试探。
       *   但在**跨 realm**（iframe 元素调用父 realm 的 getter）时，
       *   原生 getter 也会误抛 —— 那种情况必须放行，否则正常功能报错，
       *   比未伪装更显眼。
       *   判定方法：this 的原型链里是否出现过 DOM 接口原型。
       */
      const makeGetter = new Function(
        'brandCheck', 'getter', 'gname', 'sanitize',
        'function isPlainObject(o) {' +
        '  try {' +
        '    if (o === null || typeof o !== "object") return false;' +
        '    var p = Object.getPrototypeOf(o);' +
        '    return p === Object.prototype || p === null;' +
        '  } catch (e) { return false; }' +
        '}' +
        'var holder = {};' +
        'holder[gname] = ({ [gname]() {' +
        '  if (brandCheck && isPlainObject(this)) {' +
        '    try { brandCheck.call(this); } catch (e) { sanitize(e); throw e; }' +
        '  }' +
        '  try { return getter.call(this); }' +
        '  catch (e) { sanitize(e); throw e; }' +
        '} })[gname];' +
        'return holder[gname];'
      );

      const makeMethod = new Function(
        'impl', 'name', 'sanitize',
        'var holder = {};' +
        'holder[name] = ({ [name]() {' +
        '  try { return impl.apply(this, arguments); }' +
        '  catch (e) { sanitize(e); throw e; }' +
        '} })[name];' +
        'return holder[name];'
      );

      /** 包装实例方法，保留原 length，toString 回 native */
      const wrapMethod = (proto, name, impl) => {
        try {
          if (!proto) { return null; }
          const orig = proto[name];
          if (typeof orig !== 'function') { return null; }
          const fn = makeMethod(impl, name, cleanStack);
          registry.set(fn, orig);
          try {
            Object.defineProperty(fn, 'length', {
              value: orig.length, configurable: true, enumerable: false
            });
          } catch (e) {}
          try {
            Object.defineProperty(proto, name, {
              value: fn, writable: true, enumerable: false, configurable: true
            });
          } catch (e) {}
          return orig;
        } catch (e) { return null; }
      };

      /** 原型访问器覆写 */
      const wrapAccessor = (proto, prop, valueOrFn) => {
        try {
          if (!proto) { return; }
          const d = Object.getOwnPropertyDescriptor(proto, prop)
                 || Object.getOwnPropertyDescriptor(Object.getPrototypeOf(proto) || {}, prop);
          const origGet = d && d.get ? d.get : null;
          const getter = typeof valueOrFn === 'function' ? valueOrFn : () => valueOrFn;
          const g = makeGetter(origGet, getter, 'get ' + prop, cleanStack);
          // 登记「该 getter 在真机上应有的 toString 文本」。
          // 不要存原函数：原函数可能是 polyfill 或 shim，
          // 打印出来会泄露实现；也不要用 fn.name（测试环境里可能只是 'get'）。
          registry.set(g, nativeSrc('get ' + prop));
          const out = { get: g, configurable: true, enumerable: d ? d.enumerable : true };
          if (d && d.set) { out.set = d.set; }
          Object.defineProperty(proto, prop, out);
        } catch (e) {}
      };

      // ================= 4. 种子随机数 =================
      // 注意：seed 用于 geolocation 抖动等**非指纹**用途。
      // 指纹噪声统一用 MODEL_SEED（同机型一致）。
      let s = (__SEED__) >>> 0;
      const rand = () => {
        s |= 0; s = s + 0x6D2B79F5 | 0;
        let t = Math.imul(s ^ s >>> 15, 1 | s);
        t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
        return ((t ^ t >>> 14) >>> 0) / 4294967296;
      };
      let ms = (__MODEL_SEED__) >>> 0;
      const mrand = () => {
        ms |= 0; ms = ms + 0x6D2B79F5 | 0;
        let t = Math.imul(ms ^ ms >>> 15, 1 | ms);
        t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
        return ((t ^ t >>> 14) >>> 0) / 4294967296;
      };

      // ================= 5. Navigator / Screen =================
      // 这些常量提到最外层：iframe 注入 / Worker 注入都要复用，
      // 若留在 try 块内，闭包引用会变成 undefined（跨作用域踩过坑）。
      const UA = __UA__;
      const LANG = __LANG__;
      const LANGS = __LANG_LIST__;
      const HC = __HC__;
      const PLATFORM = __ISIPAD__ ? 'iPad' : 'iPhone';
      const UA_PREFIX_APP = __ISIPAD__
        ? '5.0 (iPad; CPU OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1'
        : '5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1';
      const VENDOR = 'Apple Computer, Inc.';

      try {
        const NP = Navigator.prototype;
        wrapAccessor(NP, 'userAgent', UA);
        wrapAccessor(NP, 'appVersion', UA_PREFIX_APP);
        wrapAccessor(NP, 'platform', PLATFORM);
        wrapAccessor(NP, 'vendor', VENDOR);
        wrapAccessor(NP, 'language', LANG);
        wrapAccessor(NP, 'languages', LANGS);
        wrapAccessor(NP, 'hardwareConcurrency', HC);
        wrapAccessor(NP, 'maxTouchPoints', 5);
        // deviceMemory 在 iOS WebKit 上不存在（Safari 从未实现）——
        // 这里**不主动创建**，否则凭空多出一个真机没有的属性。
        if (__DM__ > 0 && typeof navigator.deviceMemory !== 'undefined') {
          wrapAccessor(NP, 'deviceMemory', __DM__);
        }
      } catch (e) {}

      try {
        const SP = Screen.prototype;
        wrapAccessor(SP, 'width', __SW__);
        wrapAccessor(SP, 'height', __SH__);
        wrapAccessor(SP, 'availWidth', __SW__);
        wrapAccessor(SP, 'availHeight', __SH__ - __AVAILINSET__);
        wrapAccessor(SP, 'availTop', 0);
        wrapAccessor(SP, 'availLeft', 0);
        wrapAccessor(SP, 'colorDepth', 24);
        wrapAccessor(SP, 'pixelDepth', 24);
      } catch (e) {}

      try {
        if (window.ScreenOrientation && ScreenOrientation.prototype) {
          wrapAccessor(ScreenOrientation.prototype, 'type', 'portrait-primary');
          wrapAccessor(ScreenOrientation.prototype, 'angle', 0);
        }
        if (window.visualViewport) {
          const VP = Object.getPrototypeOf(window.visualViewport);
          wrapAccessor(VP, 'width', __SW__);
          wrapAccessor(VP, 'height', __SH__ - 74);
          wrapAccessor(VP, 'scale', 1);
        }
      } catch (e) {}

      try {
        if (window.devicePixelRatio !== undefined) {
          Object.defineProperty(window, 'devicePixelRatio', {
            get: makeGetter(null, () => __DPR__, 'get devicePixelRatio', cleanStack),
            configurable: true, enumerable: true
          });
        }
      } catch (e) {}

      // ================= 6. 时区 =================
      try {
        const TZ = __TZ__;
        const origResolved = Intl.DateTimeFormat.prototype.resolvedOptions;
        wrapMethod(Intl.DateTimeFormat.prototype, 'resolvedOptions', function () {
          const o = origResolved.call(this);
          if (!o.timeZone || o.timeZone === 'UTC') { o.timeZone = TZ; }
          return o;
        });
      } catch (e) {}
      try {
        const off = __TZOFFSET__;
        wrapMethod(Date.prototype, 'getTimezoneOffset', function () { return off; });
      } catch (e) {}

      // ================= 7. matchMedia 与 screen 对齐 =================
      try {
        if (window.matchMedia) {
          const origMM = window.matchMedia;
          const W = __SW__, H = __SH__, DP = __DPR__;
          const rewrite = (query) => {
            const q = String(query || '');
            let m;
            if ((m = /width\s*:\s*(\d+)px/.exec(q)))       { return { matches: W === +m[1], media: q }; }
            if ((m = /max-width\s*:\s*(\d+)px/.exec(q)))   { return { matches: W <= +m[1], media: q }; }
            if ((m = /min-width\s*:\s*(\d+)px/.exec(q)))   { return { matches: W >= +m[1], media: q }; }
            if ((m = /height\s*:\s*(\d+)px/.exec(q)))      { return { matches: H === +m[1], media: q }; }
            if ((m = /max-height\s*:\s*(\d+)px/.exec(q)))  { return { matches: H <= +m[1], media: q }; }
            if ((m = /min-height\s*:\s*(\d+)px/.exec(q)))  { return { matches: H >= +m[1], media: q }; }
            if ((m = /resolution\s*:\s*([\d.]+)dppx/.exec(q))) {
              return { matches: Math.abs(DP - parseFloat(m[1])) < 0.01, media: q };
            }
            if (/orientation\s*:\s*portrait/.test(q))  { return { matches: H >= W, media: q }; }
            if (/orientation\s*:\s*landscape/.test(q)) { return { matches: W > H, media: q }; }
            if (/\(pointer\s*:\s*coarse\)/.test(q))    { return { matches: true, media: q }; }
            if (/\(pointer\s*:\s*fine\)/.test(q))      { return { matches: false, media: q }; }
            if (/\(hover\s*:\s*hover\)/.test(q))       { return { matches: false, media: q }; }
            if (/\(hover\s*:\s*none\)/.test(q))        { return { matches: true, media: q }; }
            return null;
          };
          const mm = makeMethod(function matchMedia(query) {
            const base = origMM.call(window, query);
            const fake = rewrite(query);
            if (!fake) { return base; }
            return {
              matches: fake.matches, media: fake.media, onchange: null,
              addListener() {}, removeListener() {},
              addEventListener() {}, removeEventListener() {},
              dispatchEvent() { return false; }
            };
          }, 'matchMedia', cleanStack);
          registry.set(mm, origMM);
          window.matchMedia = mm;
        }
      } catch (e) {}

      // ================= 8. WebGL =================
      try {
        const patchGL = (proto) => {
          if (!proto) { return; }
          const orig = proto.getParameter;
          wrapMethod(proto, 'getParameter', function (p) {
            if (p === 37445) { return __GLV__; }
            if (p === 37446) { return __GLR__; }
            return orig.call(this, p);
          });
        };
        patchGL(WebGLRenderingContext.prototype);
        patchGL(WebGL2RenderingContext.prototype);
      } catch (e) {}

      // ================= 9. WebGPU adapter =================
      try {
        if (window.GPUAdapter && GPUAdapter.prototype) {
          const origInfo = GPUAdapter.prototype.requestAdapterInfo;
          if (origInfo) {
            wrapMethod(GPUAdapter.prototype, 'requestAdapterInfo', function () {
              const r = origInfo.call(this);
              const build = (info) => {
                const out = Object.assign({}, info);
                out.vendor = __GLV__;
                out.architecture = 'apple';
                out.device = __GLR__;
                out.description = __GLR__;
                return out;
              };
              return r && r.then ? r.then(build) : r;
            });
          }
        }
      } catch (e) {}

      // ================= 10. Canvas 噪声（默认关闭） =================
      // 理由见文件头：真机同型号 Canvas 哈希一致，逐环境噪声反而是破绽。
      // 开启时使用**机型级**种子，同机型所有环境共享同一份扰动。
      if (__CANVAS__) {
        try {
          const origGet = CanvasRenderingContext2D.prototype.getImageData;
          wrapMethod(CanvasRenderingContext2D.prototype, 'getImageData', function () {
            const img = origGet.apply(this, arguments);
            const n = Math.min(img.data.length, 4096);
            for (let i = 0; i < n; i += 4) {
              const jitter = Math.floor(mrand() * 3) - 1;
              img.data[i] = Math.max(0, Math.min(255, img.data[i] + jitter));
              img.data[i + 1] = Math.max(0, Math.min(255, img.data[i + 1] + jitter));
              img.data[i + 2] = Math.max(0, Math.min(255, img.data[i + 2] + jitter));
            }
            return img;
          });
        } catch (e) {}
      }

      // ================= 11. Audio 噪声（默认关闭） =================
      if (__AUDIO__) {
        try {
          const origGetChannel = AnalyserNode.prototype.getFloatFrequencyData;
          wrapMethod(AnalyserNode.prototype, 'getFloatFrequencyData', function (arr) {
            origGetChannel.call(this, arr);
            for (let i = 0; i < arr.length; i++) { arr[i] += (mrand() - 0.5) * 0.02; }
            return undefined;
          });
        } catch (e) {}
      }

      // ================= 12. 字体 =================
      try {
        const FONTS = __FONTS__;
        const fontSet = new Set(FONTS);
        if (document.fonts && FontFaceSet.prototype) {
          const origCheck = FontFaceSet.prototype.check;
          if (origCheck) {
            wrapMethod(FontFaceSet.prototype, 'check', function (font, text) {
              const name = String(font || '').replace(/["']/g, '').split(/\s+/)[0];
              if (name && !fontSet.has(name) && /^[A-Z]/.test(name)) {
                try { origCheck.call(this, font, text); } catch (e) {}
              }
              return origCheck.call(this, font, text);
            });
          }
        }
      } catch (e) {}

      // ================= 13. 语音 =================
      try {
        const VOICES = __VOICES__;
        if (window.speechSynthesis && SpeechSynthesisVoice) {
          const origGetVoices = SpeechSynthesis.prototype.getVoices;
          wrapMethod(SpeechSynthesis.prototype, 'getVoices', function () {
            const real = origGetVoices.call(this) || [];
            return VOICES.map((v) => {
              const found = real.find((r) => (r.voiceURI || '').indexOf(v.voiceURI) !== -1);
              return found || { name: v.name, lang: v.lang, voiceURI: v.voiceURI, localService: true, default: false };
            });
          });
          const d = Object.getOwnPropertyDescriptor(SpeechSynthesisVoice.prototype, 'name');
          if (d && d.get) {
            const origName = d.get;
            Object.defineProperty(SpeechSynthesisVoice.prototype, 'name', {
              get: makeGetter(origName, function () {
                const n = origName.call(this);
                const hit = VOICES.find((v) => (this.voiceURI || '').indexOf(v.voiceURI) !== -1);
                return hit ? hit.name : n;
              }, 'get name', cleanStack),
              configurable: true, enumerable: true
            });
          }
        }
      } catch (e) {}

      // ================= 14. MediaDevices =================
      try {
        if (navigator.mediaDevices && MediaDevices.prototype) {
          const origEnum = MediaDevices.prototype.enumerateDevices;
          if (origEnum) {
            wrapMethod(MediaDevices.prototype, 'enumerateDevices', function () {
              return origEnum.call(this).then((list) => list.map((d, i) => ({
                deviceId: d.deviceId || ('default-' + i),
                groupId: d.groupId || 'group-0',
                kind: d.kind,
                label: ''
              })));
            });
          }
        }
      } catch (e) {}

      // ================= 15. Storage 配额 + 预加载 =================
      try {
        if (StorageManager && StorageManager.prototype && typeof navigator.storage !== 'undefined') {
          const origEstimate = StorageManager.prototype.estimate;
          if (origEstimate) {
            wrapMethod(StorageManager.prototype, 'estimate', function () {
              const r = origEstimate.call(this);
              return r && r.then ? r.then((o) => ({
                quota: 2147483648,
                usage: o ? o.usage : 0
              })) : r;
            });
          }
        }
      } catch (e) {}

      try {
        const PRELOAD = __STORAGE__;
        const seedStorage = (storage, data) => {
          if (!storage || !data || typeof data !== 'object') { return; }
          try {
            if (storage.length !== 0) { return; }
            for (const k of Object.keys(data)) { storage.setItem(k, data[k]); }
          } catch (e) {}
        };
        seedStorage(window.localStorage, PRELOAD.local);
        seedStorage(window.sessionStorage, PRELOAD.session);
      } catch (e) {}

      // ================= 16. ServiceWorker 屏蔽 =================
      // 真机 Safari 里 ServiceWorker 存在但受限；这里让它可枚举、
      // 可注册但 getRegistrations 返回空，避免暴露跨环境缓存。
      try {
        if (navigator.serviceWorker) {
          const sw = navigator.serviceWorker;
          const noop = () => Promise.resolve(undefined);
          if (sw.ready) {
            wrapAccessor(Object.getPrototypeOf(sw), 'ready', new Promise(() => {}));
          }
          if (typeof sw.getRegistrations === 'function') {
            wrapMethod(Object.getPrototypeOf(sw), 'getRegistrations', function () {
              return Promise.resolve([]);
            });
          }
        }
      } catch (e) {}

      // ================= 17. iframe 递归注入 =================
      // 父页面读子 frame 的 navigator 做对比是经典探测；
      // 拿到 contentWindow / contentDocument 的瞬间再注入一遍。
      try {
        const injectedFrames = new WeakSet();
        const injectFrame = (win) => {
          try {
            if (!win || injectedFrames.has(win)) { return; }
            injectedFrames.add(win);
            const b = bus(win);
            if (b.installed) { return; }
            b.installed = true;
            // 子 frame 的 Navigator / Screen 独立，需要重新打一遍
            const NP = win.Navigator && win.Navigator.prototype;
            if (NP) {
              const sub = (prop, fn) => {
                try {
                  const d = Object.getOwnPropertyDescriptor(NP, prop);
                  const orig = d && d.get ? d.get : null;
                  Object.defineProperty(NP, prop, {
                    get: makeGetter(orig, fn, 'get ' + prop, cleanStack),
                    configurable: true, enumerable: d ? d.enumerable : true
                  });
                } catch (e) {}
              };
              sub('userAgent', () => UA);
              sub('appVersion', () => UA_PREFIX_APP);
              sub('platform', () => PLATFORM);
              sub('language', () => LANG);
              sub('languages', () => LANGS);
              sub('hardwareConcurrency', () => HC);
              sub('vendor', () => VENDOR);
            }
          } catch (e) {}
        };
        // 立即处理已存在的 frame
        try {
          for (let i = 0; i < window.frames.length; i++) {
            try { injectFrame(window.frames[i]); } catch (e) {}
          }
        } catch (e) {}

        const patchFrameAccess = (proto) => {
          if (!proto) { return; }
          ['contentWindow', 'contentDocument'].forEach((prop) => {
            try {
              const d = Object.getOwnPropertyDescriptor(proto, prop);
              if (!d || !d.get) { return; }
              const orig = d.get;
              Object.defineProperty(proto, prop, {
                get: makeGetter(orig, function () {
                  const r = orig.call(this);
                  try {
                    if (prop === 'contentWindow') { injectFrame(r); }
                    else if (r && r.defaultView) { injectFrame(r.defaultView); }
                  } catch (e) {}
                  return r;
                }, 'get ' + prop, cleanStack),
                configurable: true, enumerable: d.enumerable
              });
            } catch (e) {}
          });
        };
        patchFrameAccess(HTMLIFrameElement.prototype);
        patchFrameAccess(HTMLFrameElement.prototype);
      } catch (e) {}

      // ================= 18. Worker 注入 =================
      // Worker 里的 navigator 是独立的，不注入就暴露真值。
      try {
        const OrigWorker = window.Worker;
        if (OrigWorker) {
          const BOOT = '__hbWorkerBootstrap';
          const cfgJson = JSON.stringify({
            userAgent: UA, appVersion: UA_PREFIX_APP, platform: PLATFORM,
            language: LANG, languages: LANGS, hardwareConcurrency: HC,
            screen: { width: __SW__, height: __SH__, devicePixelRatio: __DPR__, availWidth: __SW__, availHeight: __SH__ - __AVAILINSET__, colorDepth: 24, pixelDepth: 24 },
            tz: __TZ__, tzOffset: __TZOFFSET__
          });
          const bootstrap = '/* ' + BOOT + ' */\n' +
            'globalThis.__HB_CFG = ' + cfgJson + ';\n' +
            '(function(){try{' +
            'var c=globalThis.__HB_CFG;' +
            'var N=self.Navigator&&self.Navigator.prototype;' +
            'if(N){' +
            '  var def=function(p,v){try{var d=Object.getOwnPropertyDescriptor(N,p);' +
            '    Object.defineProperty(N,p,{get:function(){return typeof v==="function"?v():v;},' +
            '    configurable:true,enumerable:d?d.enumerable:true});}catch(e){}};' +
            '  def("userAgent",c.userAgent);def("appVersion",c.appVersion);' +
            '  def("platform",c.platform);def("language",c.language);' +
            '  def("languages",c.languages);def("hardwareConcurrency",c.hardwareConcurrency);' +
            '  def("vendor","Apple Computer, Inc.");' +
            '}' +
            'if(self.Date&&self.Date.prototype&&c.tzOffset!=null){' +
            '  var od=self.Date.prototype.getTimezoneOffset;' +
            '  self.Date.prototype.getTimezoneOffset=function(){return c.tzOffset;};' +
            '}' +
            '}catch(e){}})();\n';

          const needsInject = (url) => {
            const u = String(url || '');
            if (u.indexOf('blob:') === 0) { return true; }
            try {
              const same = new URL(u, location.href).origin === location.origin;
              return same;
            } catch (e) { return false; }
          };

          const Wrapped = makeMethod(function Worker(url, opts) {
            if (!needsInject(url)) {
              return Reflect.construct(OrigWorker, arguments, new.target || OrigWorker);
            }
            try {
              const href = (url instanceof URL) ? url.href : String(url);
              if (href.indexOf('blob:') === 0) {
                const xhr = new XMLHttpRequest();
                xhr.open('GET', href, false);
                xhr.send();
                if (xhr.status === 200 && xhr.responseText.indexOf(BOOT) === -1) {
                  const src = bootstrap + '\n;\n' + xhr.responseText;
                  const blob = new Blob([src], { type: 'application/javascript' });
                  const url2 = URL.createObjectURL(blob);
                  const w = Reflect.construct(OrigWorker, [url2, opts], new.target || OrigWorker);
                  setTimeout(() => { try { URL.revokeObjectURL(url2); } catch (e) {} }, 30000);
                  return w;
                }
              }
              // 同源脚本：用 importScripts 包装
              const wrapped = bootstrap + '\nimportScripts(' + JSON.stringify(href) + ');\n';
              const blob = new Blob([wrapped], { type: 'application/javascript' });
              return Reflect.construct(OrigWorker, [URL.createObjectURL(blob), opts], new.target || OrigWorker);
            } catch (e) {
              return Reflect.construct(OrigWorker, arguments, new.target || OrigWorker);
            }
          }, 'Worker', cleanStack);
          registry.set(Wrapped, OrigWorker);
          Wrapped.prototype = OrigWorker.prototype;
          try { window.Worker = Wrapped; } catch (e) {}
        }
      } catch (e) {}

      // ================= 19. WebRTC =================
      try {
        const RTCMODE = __RTCMODE__;
        const EXIT_IP = __EXITIP__;
        const isValidIP = (ip) => {
          if (!ip || /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.|169\.254\.|::1$|fe80:)/.test(ip)) { return false; }
          return /^(\d{1,3}\.){3}\d{1,3}$/.test(ip) || /:/.test(ip);
        };
        if (window.RTCPeerConnection) {
          const OrigRTC = window.RTCPeerConnection;
          if (RTCMODE === 'disabled') {
            try { delete window.RTCPeerConnection; } catch (e) { window.RTCPeerConnection = undefined; }
            try { delete window.webkitRTCPeerConnection; } catch (e) {}
          } else if (RTCMODE === 'altered' && isValidIP(EXIT_IP)) {
            const rewrite = (sdp) => {
              if (typeof sdp !== 'string') { return sdp; }
              return sdp
                .replace(/(\bcandidate:\S+ \d+ \S+ \d+ )(?:\d{1,3}\.){3}\d{1,3}( \d+ typ )/g, '$1' + EXIT_IP + '$2')
                .replace(/(\bcandidate:\S+ \d+ \S+ \d+ )[0-9a-f:]{2,}( \d+ typ )/gi, '$1' + EXIT_IP + '$2')
                .replace(/(a=connection:)\S+/g, '$1' + EXIT_IP)
                .replace(/(\na=relay-address:)[^\r\n]+/g, '$1' + EXIT_IP);
            };
            const Wrapped = makeMethod(function RTCPeerConnection(cfg) {
              const pc = Reflect.construct(OrigRTC, arguments, new.target || OrigRTC);
              return pc;
            }, 'RTCPeerConnection', cleanStack);
            registry.set(Wrapped, OrigRTC);
            // 改写 candidate / localDescription
            try {
              const origAdd = OrigRTC.prototype.addEventListener;
              const origCreateOffer = OrigRTC.prototype.createOffer;
              const origCreateAnswer = OrigRTC.prototype.createAnswer;
              if (origCreateOffer) {
                wrapMethod(OrigRTC.prototype, 'createOffer', function () {
                  const r = origCreateOffer.apply(this, arguments);
                  return r && r.then ? r.then((d) => {
                    if (d && d.sdp) { d.sdp = rewrite(d.sdp); }
                    return d;
                  }) : r;
                });
              }
              if (origCreateAnswer) {
                wrapMethod(OrigRTC.prototype, 'createAnswer', function () {
                  const r = origCreateAnswer.apply(this, arguments);
                  return r && r.then ? r.then((d) => {
                    if (d && d.sdp) { d.sdp = rewrite(d.sdp); }
                    return d;
                  }) : r;
                });
              }
              const d = Object.getOwnPropertyDescriptor(OrigRTC.prototype, 'localDescription');
              if (d && d.get) {
                Object.defineProperty(OrigRTC.prototype, 'localDescription', {
                  get: makeGetter(d.get, function () {
                    const desc = d.get.call(this);
                    if (desc && desc.sdp) {
                      return { type: desc.type, sdp: rewrite(desc.sdp) };
                    }
                    return desc;
                  }, 'get localDescription', cleanStack),
                  configurable: true, enumerable: d.enumerable
                });
              }
            } catch (e) {}
            try { window.RTCPeerConnection = Wrapped; } catch (e) {}
            try { window.webkitRTCPeerConnection = Wrapped; } catch (e) {}
          }
        }
      } catch (e) {}

      // ================= 20. Geolocation =================
      try {
        const geoError = {
          code: 1, message: 'User denied Geolocation',
          PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3
        };
        if (__HASGEO__ && navigator.geolocation) {
          const jLat = __GEOLAT__ + (rand() - 0.5) * 0.04;
          const jLon = __GEOLON__ + (rand() - 0.5) * 0.04;
          const fakePos = () => ({
            coords: {
              latitude: jLat, longitude: jLon, accuracy: 80,
              altitude: null, altitudeAccuracy: null, heading: null, speed: null
            },
            timestamp: Date.now()
          });
          const GP = Geolocation.prototype;
          wrapMethod(GP, 'getCurrentPosition', function (success, error) {
            setTimeout(() => { try { success(fakePos()); } catch (e) {} }, 10);
          });
          wrapMethod(GP, 'watchPosition', function (success) {
            setTimeout(() => { try { success(fakePos()); } catch (e) {} }, 10);
            return 1;
          });
          wrapMethod(GP, 'clearWatch', function () {});
        } else if (navigator.geolocation) {
          const GP = Geolocation.prototype;
          wrapMethod(GP, 'getCurrentPosition', function (success, error) {
            if (error) { setTimeout(() => { try { error(geoError); } catch (e) {} }, 10); }
          });
          wrapMethod(GP, 'watchPosition', function (success, error) {
            if (error) { setTimeout(() => { try { error(geoError); } catch (e) {} }, 10); }
            return 0;
          });
        }
      } catch (e) {}

      // ================= 21. 收尾：清掉配置痕迹 =================
      try { delete globalThis.__HB_CFG; } catch (e) {}

    } catch (e) {}
    })();
    """#
}
