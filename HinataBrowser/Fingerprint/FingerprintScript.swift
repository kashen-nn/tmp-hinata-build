import Foundation

/// 指纹引擎 = Octo 本体（Mitchell 指示：全部照抄 Octo）。
///
/// 引擎脚本直接取自 Octo 3.2.0 安装包内的 fingerprint.js 原文，一字未改。
/// 工作方式与 Octo 完全一致：App 把环境配置序列化成一个 JSON 对象，
/// 在引擎运行前写入 window.__FP_CONFIG，引擎读完即删。配置字段与
/// Octo 的 __FP_CONFIG 同构：languages / platform / hardwareConcurrency /
/// deviceMemory / timezone / screen / storageQuota / localStoragePreload /
/// webrtcPolicy / webrtc.static / udpSupported，值来自本环境（含出口
/// 对齐后的语言、时区与出口 IP）。
///
/// UA 不在配置里——与 Octo 一样，由原生侧 customUserAgent 设置。
/// 表单提交快照（POST 原样重发用）不是指纹面，单独一小段附在引擎之后：
/// 字段经 WKScriptMessageHandler 直送原生侧存储，页面里不留全局变量。
enum FingerprintScript {

    static func source(for profile: BrowserProfile, geo: GeoResult?) -> String {
        let cfg = config(for: profile, geo: geo)
        let data = (try? JSONSerialization.data(withJSONObject: cfg, options: [.sortedKeys])) ?? Data()
        let json = String(data: data, encoding: .utf8) ?? "{}"
        return "window.__FP_CONFIG = " + json + ";\n" + octoEngine
    }

    private static func config(for profile: BrowserProfile, geo: GeoResult?) -> [String: Any] {
        // 语言列表来源（照 Octo MobileConfigDTO 的来源枚举）：
        // manual 手动列表优先，其次 ip 出口定位（ipapi languages 字段），
        // 都没有时回退环境自带语言。
        var languages: [String]
        if let m = profile.languagesManual, !m.isEmpty {
            languages = m
        } else if let gl = geo?.languages, !gl.isEmpty {
            languages = gl
        } else {
            let short = String(profile.language.prefix(2))
            languages = [profile.language]
            if short.count == 2, short != profile.language { languages.append(short) }
        }

        var cfg: [String: Any] = [
            "languages": languages,
            "platform": profile.platform,
            "hardwareConcurrency": profile.hardwareConcurrency,
            "deviceMemory": profile.deviceMemory,
            "timezone": profile.timezoneID,
            "screen": [
                "width": profile.screenWidth,
                "height": profile.screenHeight,
                "devicePixelRatio": profile.devicePixelRatio,
                "colorDepth": 24
            ],
            "viewportHeight": profile.screenHeight,
            "requestDelaySec": 0,
            "storageQuota": 2_147_483_648,
            "localStoragePreload": ["__octo": "{\"visibility\":\"visible\"}"]
        ]

        // WebRTC 按 Octo 的 proxyIP 模式：出口 IP 写进 static.ip4，
        // 本地候选地址换成按 seed 派生的假局域网地址，UDP 标记不支持。
        if let ip = geo?.ip, ip.split(separator: ".").count == 4 {
            let local = "192.168.1.\(2 + (abs(profile.seed) % 250))"
            cfg["webrtcPolicy"] = "proxyIP"
            cfg["webrtc"] = [
                "static": ["ip4": ip, "local": local],
                "servers": []
            ] as [String: Any]
            cfg["udpSupported"] = false
        }
        return cfg
    }

    // MARK: - Octo 3.2.0 fingerprint.js 原文（勿改）

    private static let octoEngine = #"""
(()=>{var Qe=Symbol.for("octo");function v(e){let t=e||(typeof window<"u"?window:null);if(!t)return Object.create(null);let r=t[Qe];if(r)return r;r=Object.create(null);try{Object.defineProperty(t,Qe,{value:r,enumerable:!1,configurable:!1,writable:!1})}catch{try{t[Qe]=r}catch{}}return r}var le;try{if(self!==top){let e=v(top);e&&e.registry&&(le=e.registry)}}catch{}if(!le){let e=v();if(e.registry)le=e.registry;else{le=new WeakMap;try{e.registry=le}catch{}}}var b=le,et=Function.prototype.toString,tt=!!v().installed;if(!tt){try{v().installed=!0}catch{}let e={toString(){try{let t=b.get(this);if(t)return typeof t=="string"?t:et.call(t)}catch{}return et.call(this)}}.toString;b.set(e,et);try{Function.prototype.toString=e}catch{}}function rt(e,t){for(let r=0;r<t.length;r++){let n=Object.getOwnPropertyDescriptor(e,t[r]);if(n&&typeof n.get=="function")return n.get}return null}var Ae=new Map;try{Ae.set(Navigator.prototype,rt(Navigator.prototype,["appName","appCodeName","product","userAgent"]))}catch{}try{Ae.set(Screen.prototype,rt(Screen.prototype,["availWidth","width","colorDepth"]))}catch{}try{Ae.set(WorkerNavigator.prototype,rt(WorkerNavigator.prototype,["appName","appCodeName","product","userAgent"]))}catch{}var Ot=Ae;var Mt={};try{if(globalThis.__FP_CONFIG){Mt=globalThis.__FP_CONFIG;try{delete globalThis.__FP_CONFIG}catch{}}}catch{}var p=Mt,E=p.screen||null,X=E&&E.devicePixelRatio!=null?Number(E.devicePixelRatio):null;var _r=/^[^\n]*@(?:octo:\/\/fp|user-script|web-inspector:\/\/bootstrap\.js):\d+:\d+[^\n]*\n?/gm;function D(e){if(e&&typeof e.stack=="string")try{e.stack=e.stack.replace(_r,"")}catch{}return e}function A(e){return"function "+e+`() {
    [native code]
}`}function zr(e,t){return{[e](){try{let r=t.apply(this,arguments);return r&&typeof r.then=="function"?r.then(void 0,n=>{throw D(n),n}):r}catch(r){throw D(r),r}}}[e]}function nt(e,t){return t&&b.set(e,t),e}function N(e,t,r){try{let n=Object.getOwnPropertyDescriptor(e,t)||Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e)||{},t),o=n&&n.get,a=o||Ot.get(e),i="get "+t,l={};l[i]={[i](){try{return a&&a.call(this),r()}catch(c){throw D(c),c}}}[i];let s=l[i];o?nt(s,o):b.set(s,A(i)),Object.defineProperty(e,t,{get:s,set:n&&n.set,configurable:!0,enumerable:n?n.enumerable:!0})}catch{}}function C(e,t,r){try{let n=e[t],o=zr(t,r);if(typeof n=="function"){nt(o,n);try{Object.defineProperty(o,"length",{value:n.length,configurable:!0})}catch{}}else b.set(o,A(t));return e[t]=o,typeof n=="function"?n:null}catch{return null}}function De(e,t){let r={[e](){return t.apply(this,arguments)}}[e];return b.set(r,A(e)),r}function q(e){if(!e)throw D(new TypeError("Constructor requires 'new' operator"))}function Gr(e){function t(){throw D(new TypeError("Illegal constructor"))}try{Object.defineProperty(t,"name",{value:e,configurable:!0})}catch{}try{Object.defineProperty(t,"length",{value:0,configurable:!0})}catch{}b.set(t,A(e));try{Object.defineProperty(t.prototype,"constructor",{value:t,writable:!0,enumerable:!1,configurable:!0})}catch{}return t}function Q(e){if(typeof window>"u")return null;if(window[e]!=null)return window[e];let t=Gr(e);try{Object.defineProperty(window,e,{value:t,writable:!0,enumerable:!1,configurable:!0})}catch{try{window[e]=t}catch{}}return t}function Z(e,t,r){try{Object.defineProperty(t,"name",{value:e,configurable:!0})}catch{}if(r){try{Object.defineProperty(t,"length",{value:r.length,configurable:!0})}catch{}nt(t,r)}else b.set(t,A(e));if(t.prototype)try{Object.defineProperty(t.prototype,"constructor",{value:t,writable:!0,enumerable:!1,configurable:!0})}catch{}return t}var kt=864e5,Ee=Date,xt=Intl.DateTimeFormat,_=Ee.prototype,Br=_.getTime,Hr=_.setUTCFullYear,Yr=_.setUTCHours,ee=[_.getFullYear,_.getMonth,_.getDate,_.getHours,_.getMinutes,_.getSeconds,_.getMilliseconds],we;function Ne(){if(we!==void 0)return we;if(we=null,!p.timezone)return null;let e;try{e=new xt("en-US",{timeZone:p.timezone,hourCycle:"h23",era:"short",year:"numeric",month:"numeric",day:"numeric",hour:"numeric",minute:"numeric",second:"numeric"})}catch{return null}function t(l,s,c,u,d,h,g){let m=new Ee(0);return Hr.call(m,l,s,c),Yr.call(m,u,d,h,g),Br.call(m)}let r=NaN,n=NaN;function o(l){if(l!==l)return NaN;let s=l-(l%1e3+1e3)%1e3;if(s===r)return n;let c={},u=e.formatToParts(s);for(let g=0;g<u.length;g++)c[u[g].type]=u[g].value;let d=/^B/.test(c.era)?1-+c.year:+c.year,h=+c.hour==24?0:+c.hour;return n=t(d,+c.month-1,+c.day,h,+c.minute,+c.second,0)-s,r=s,n}function a(l){if(l!==l)return NaN;let s=o(l-kt),c=o(l+kt);if(s!==s||c!==c)return l-o(l);if(s===c)return l-s;let u=l-s,d=l-c,h=o(u)===s,g=o(d)===c;return h&&g?u<d?u:d:h?u:g?d:u}let i=null;try{i=new xt().resolvedOptions().timeZone}catch{}return we={isDeviceZone:i===p.timezone,offsetMs:o,wallToInstant:a,wallOf(l){return l+o(l)},deviceWall(l){if(l!==l)return NaN;let s=new Ee(l);return t(ee[0].call(s),ee[1].call(s),ee[2].call(s),ee[3].call(s),ee[4].call(s),ee[5].call(s),ee[6].call(s))},timezoneOffsetMinutes(l){let s=o(l);return s!==s?NaN:0-Math.trunc(s/6e4)},isDST(l){let s=o(l);if(s!==s)return!1;let c=new Ee(l+s).getUTCFullYear(),u=o(t(c,0,1,0,0,0,0)),d=o(t(c,6,1,0,0,0,0));return s>Math.min(u,d)}},we}var At=new WeakMap;function Dt(e){if(e&&!At.has(e)){try{e.document}catch{return}At.set(e,!0),e.queueMicrotask(function(){Vr(e)})}}function Vr(e){try{if(v(e).installed)return}catch{}try{let r=e.Function.prototype.toString,o=new e.Function("proxiedFns","nativeTS","sanitize",'return function toString() {try {var t = proxiedFns.get(this);if (t) return typeof t === "string" ? t : nativeTS.call(t);} catch (e) {}try { return nativeTS.call(this); }catch (e) { sanitize(e); throw e; }};')(b,r,D);b.set(o,r),Object.defineProperty(e.Function.prototype,"toString",{value:o,writable:!0,configurable:!0})}catch{}try{let a=function(i,l){try{let s=Object.getOwnPropertyDescriptor(r,i)||Object.getOwnPropertyDescriptor(Object.getPrototypeOf(r)||{},i),c=s&&s.get,u=c||n,d="get "+i,h=o(u,l,d,D);c?b.set(h,c):b.set(h,A(d)),Object.defineProperty(r,i,{get:h,configurable:!0,enumerable:!0})}catch{}},r=Object.getPrototypeOf(e.navigator),n=function(){let i=["appName","appCodeName","product","userAgent"];for(let l=0;l<i.length;l++){let s=Object.getOwnPropertyDescriptor(r,i[l]);if(s&&typeof s.get=="function")return s.get}return null}(),o=new e.Function("brandCheck","getter","gname","sanitize","var holder = {};holder[gname] = ({ [gname]() {try {if (brandCheck) brandCheck.call(this);return getter();} catch (e) { sanitize(e); throw e; }} })[gname];return holder[gname];");p.platform&&a("platform",function(){try{if(!e.frameElement)return""}catch{}return p.platform});try{let i=Object.getOwnPropertyDescriptor(r,"mediaDevices"),l=i&&i.get;if(l){let c=new e.Function("mdNativeGet","win","sanitize",'return ({ ["get mediaDevices"]() {try {var v = mdNativeGet.call(this);try { if (!win.frameElement) return null; } catch (e) {}return v;} catch (e) { sanitize(e); throw e; }} })["get mediaDevices"];')(l,e,D);b.set(c,l),Object.defineProperty(r,"mediaDevices",{get:c,configurable:!0,enumerable:!0})}}catch{}if(p.languages&&p.languages[0]){a("language",function(){return p.languages[0]});let i=null;a("languages",function(){if(i)return i;let l=new e.Array(p.languages.length);for(let s=0;s<p.languages.length;s++)l[s]=p.languages[s];return i=e.Object.freeze(l),i})}p.hardwareConcurrency&&a("hardwareConcurrency",function(){return p.hardwareConcurrency}),p.deviceMemory!=null&&a("deviceMemory",function(){return p.deviceMemory});try{let i=window.navigator.serviceWorker;i&&!Object.getOwnPropertyDescriptor(r,"serviceWorker")&&a("serviceWorker",function(){return i})}catch{}}catch{}if(p.timezone)try{let r=e.Intl.DateTimeFormat,n=r.prototype,a=new e.Function("WinDTF","WinDTFProto","tz","sanitize","function DateTimeFormat(locales, options) {try {var opts = Object.assign({}, options || {});if (!opts.timeZone) opts.timeZone = tz;var inst = new WinDTF(locales, opts);Object.setPrototypeOf(inst, WinDTFProto);return inst;} catch (e) { sanitize(e); throw e; }}DateTimeFormat.prototype = WinDTFProto;DateTimeFormat.supportedLocalesOf = WinDTF.supportedLocalesOf.bind(WinDTF);Object.setPrototypeOf(DateTimeFormat, WinDTF);return DateTimeFormat;")(r,n,p.timezone,D);Object.defineProperty(e.Intl,"DateTimeFormat",{value:a,writable:!0,configurable:!0})}catch{}let t=Ne();if(t)try{let r=e.Date,o=new e.Function("getTime","tzo","return ({ getTimezoneOffset() { return tzo(getTime.call(this)); } }).getTimezoneOffset;")(r.prototype.getTime,t.timezoneOffsetMinutes);b.set(o,A("getTimezoneOffset")),Object.defineProperty(r.prototype,"getTimezoneOffset",{value:o,writable:!0,configurable:!0})}catch{}try{e.Worker&&e!==window&&window.Worker&&(e.Worker=window.Worker)}catch{}}var Fe=new WeakSet;function Et(e){if(!e)return;let t=Object.getOwnPropertyDescriptor(e,"contentWindow");if(t&&t.get&&!Fe.has(t.get)){let n=t.get,o={"get contentWindow"(){try{let a=n.call(this);return Dt(a),a}catch(a){throw D(a),a}}}["get contentWindow"];Fe.add(o),b.set(o,n),Object.defineProperty(e,"contentWindow",{get:o,enumerable:!0,configurable:!0})}let r=Object.getOwnPropertyDescriptor(e,"contentDocument");if(r&&r.get&&!Fe.has(r.get)){let n=r.get,o={"get contentDocument"(){let a;try{a=n.call(this)}catch(i){throw D(i),i}try{a&&a.defaultView&&Dt(a.defaultView)}catch{}return a}}["get contentDocument"];Fe.add(o),b.set(o,n),Object.defineProperty(e,"contentDocument",{get:o,enumerable:!0,configurable:!0})}}function Nt(){try{Et(HTMLIFrameElement&&HTMLIFrameElement.prototype)}catch{}try{Et(typeof HTMLFrameElement=="function"?HTMLFrameElement.prototype:null)}catch{}}function Ft(e,t){if(!e||!t||e.length!==t.length)return!1;for(let r=0;r<e.length;r++)if(e[r]!==t[r])return!1;return!0}function Ut(){if(p.platform&&navigator.platform!==p.platform&&N(Navigator.prototype,"platform",function(){return p.platform}),p.languages&&!Ft(navigator.languages,p.languages)){let e=null;N(Navigator.prototype,"languages",function(){return e||(e=Object.freeze(p.languages.slice()),e)})}p.languages&&p.languages[0]&&navigator.language!==p.languages[0]&&N(Navigator.prototype,"language",function(){return p.languages[0]}),p.hardwareConcurrency&&navigator.hardwareConcurrency!==p.hardwareConcurrency&&N(Navigator.prototype,"hardwareConcurrency",function(){return p.hardwareConcurrency}),p.deviceMemory!=null&&navigator.deviceMemory!==p.deviceMemory&&N(Navigator.prototype,"deviceMemory",function(){return p.deviceMemory})}function Rt(){let e=window.document;function t(){try{return!!e.defaultView}catch{return!0}}let r=n=>()=>t()?n():0;X!=null&&N(window,"devicePixelRatio",r(function(){return X})),E&&(N(Screen.prototype,"width",r(function(){return E.width})),N(Screen.prototype,"height",r(function(){return E.height})),N(Screen.prototype,"availWidth",r(function(){return E.width})),N(Screen.prototype,"availHeight",r(function(){return E.height})),N(Screen.prototype,"colorDepth",function(){return E.colorDepth}),N(Screen.prototype,"pixelDepth",function(){return E.colorDepth}),N(window,"outerWidth",r(function(){return E.width})),N(window,"outerHeight",r(function(){return E.height})))}var $=null;function Ue(e){let t=String(e).trim(),r=E;if(!r)return null;let n;return(n=t.match(/^\(device-width:\s*([\d.]+)px\)\s*and\s*\(device-height:\s*([\d.]+)px\)$/i))?parseFloat(n[1])===r.width&&parseFloat(n[2])===r.height:(n=t.match(/^\(device-width:\s*([\d.]+)px\)$/i))?parseFloat(n[1])===r.width:(n=t.match(/^\(device-height:\s*([\d.]+)px\)$/i))?parseFloat(n[1])===r.height:(n=t.match(/^\(min-device-width:\s*([\d.]+)px\)$/i))?r.width>=parseFloat(n[1]):(n=t.match(/^\(max-device-width:\s*([\d.]+)px\)$/i))?r.width<=parseFloat(n[1]):(n=t.match(/^\(min-device-height:\s*([\d.]+)px\)$/i))?r.height>=parseFloat(n[1]):(n=t.match(/^\(max-device-height:\s*([\d.]+)px\)$/i))?r.height<=parseFloat(n[1]):(n=t.match(/^\(device-aspect-ratio:\s*(\d+)\s*\/\s*(\d+)\)$/i))?+n[1]*r.height===+n[2]*r.width:(n=t.match(/^\(min-device-aspect-ratio:\s*(\d+)\s*\/\s*(\d+)\)$/i))?r.width*+n[2]>=r.height*+n[1]:(n=t.match(/^\(max-device-aspect-ratio:\s*(\d+)\s*\/\s*(\d+)\)$/i))?r.width*+n[2]<=r.height*+n[1]:(n=t.match(/^\(resolution:\s*([\d.]+)dppx\)$/i))?parseFloat(n[1])===(X||0):(n=t.match(/^\(min-resolution:\s*([\d.]+)dppx\)$/i))?(X||0)>=parseFloat(n[1]):(n=t.match(/^\(max-resolution:\s*([\d.]+)dppx\)$/i))?(X||0)<=parseFloat(n[1]):null}function jt(e){let t=String(e).trim(),r=Ue(t);if(r!==null)return r;let n=t.split(/\)\s*and\s*\(/i);if(n.length<=1)return null;n[0]=n[0]+")",n[n.length-1]="("+n[n.length-1];for(let i=1;i<n.length-1;i++)n[i]="("+n[i]+")";let o=!1,a=!0;for(let i=0;i<n.length;i++){let l=Ue(n[i]);if(l!==null){if(o=!0,!l){a=!1;break}}else if($&&!$(n[i]).matches){a=!1;break}}return o?a:null}function It(){if(!E)return;$=window.matchMedia.bind(window);let e={matchMedia(t){let r=$(t);if(!t)return r;let n=String(t).trim(),o=Ue(n);if(o!==null){try{Object.defineProperty(r,"matches",{get(){return o},configurable:!0})}catch{}return r}let a=n.split(/\)\s*and\s*\(/i);if(a.length>1){a[0]=a[0]+")",a[a.length-1]="("+a[a.length-1];for(let s=1;s<a.length-1;s++)a[s]="("+a[s]+")";let i=!1,l=!0;for(let s=0;s<a.length;s++){let c=Ue(a[s]);if(c!==null){if(i=!0,!c){l=!1;break}}else if(!$(a[s]).matches){l=!1;break}}if(i)try{Object.defineProperty(r,"matches",{get(){return l},configurable:!0})}catch{}}return r}}.matchMedia;b.set(e,$);try{window.matchMedia=e}catch{}}var qr=/\b(device-(width|height|aspect-ratio)|(min|max)-device-(width|height|aspect-ratio)|resolution|(min|max)-resolution)\b/i,Lt=new WeakSet,Wt=new WeakMap;function Zr(e){if(e){if(e.type===4){if(!Lt.has(e)){let t=e.media.mediaText;if(qr.test(t)){let r=Wt.get(e);r||(r=t,Wt.set(e,r));let n=jt(r);if(n!==null){let o=!1;try{o=$(r).matches}catch{}if(n!==o)try{e.media.mediaText=n?"all":"not all"}catch{}}}Lt.add(e)}try{ot(e.cssRules)}catch{}}else if(e.cssRules)try{ot(e.cssRules)}catch{}}}function ot(e){if(e)for(let t=0;t<e.length;t++)Zr(e[t])}function _t(e){if(!e)return;let t=e.styleSheets;for(let r=0;r<t.length;r++)try{ot(t[r].cssRules)}catch{}}function Re(){_t(document)}function zt(){if(!E)return;let e=window.getComputedStyle,t={getComputedStyle(o,a){try{_t(o&&o.ownerDocument?o.ownerDocument:document)}catch{}return e.call(this,o,a)}}.getComputedStyle;b.set(t,e);try{window.getComputedStyle=t}catch{}document.readyState==="loading"?document.addEventListener("DOMContentLoaded",Re):Re(),window.addEventListener("load",Re);let r=0;function n(){if(!document.documentElement)return;new MutationObserver(function(a){let i=!1;for(let l=0;l<a.length&&!i;l++){let s=a[l].addedNodes;for(let c=0;c<s.length;c++){let u=s[c].tagName;if(u==="STYLE"||u==="LINK"&&s[c].rel==="stylesheet"){i=!0;break}}}i&&(clearTimeout(r),r=setTimeout(Re,50))}).observe(document.documentElement,{childList:!0,subtree:!0})}document.documentElement?n():document.addEventListener("DOMContentLoaded",n)}var te=null;function Gt(){if(!p.timezone)return null;try{let e=function(){let t=Array.prototype.slice.call(arguments);return(t.length<2||t[1]==null)&&(t[1]={}),t[1].timeZone||(t[1].timeZone=p.timezone),Reflect.construct(te,t,new.target||e)};te=Intl.DateTimeFormat,e.prototype=te.prototype,e.supportedLocalesOf=te.supportedLocalesOf.bind(te),Z("DateTimeFormat",e,te),Intl.DateTimeFormat=e}catch{}return te}function Bt(e){let t=Math.abs(e),r=Math.floor(t/60),n=t%60;return(e<=0?"+":"-")+(r<10?"0":"")+r+(n<10?"0":"")+n}function Ht(e){if(!e)return;let t=Date.prototype.getTime,r=C(Date.prototype,"getTimezoneOffset",function(){try{return e.timezoneOffsetMinutes(t.call(this))}catch{return r.call(this)}})}var it={UTC:"Coordinated Universal Time",GMT:"Greenwich Mean Time","Etc/UTC":"Coordinated Universal Time","Etc/GMT":"Greenwich Mean Time","Europe/London":"Greenwich Mean Time","Europe/Dublin":"Greenwich Mean Time","Europe/Lisbon":"Western European Standard Time","Atlantic/Canary":"Western European Standard Time","Atlantic/Azores":"Azores Standard Time","Europe/Paris":"Central European Standard Time","Europe/Berlin":"Central European Standard Time","Europe/Madrid":"Central European Standard Time","Europe/Rome":"Central European Standard Time","Europe/Amsterdam":"Central European Standard Time","Europe/Brussels":"Central European Standard Time","Europe/Vienna":"Central European Standard Time","Europe/Warsaw":"Central European Standard Time","Europe/Prague":"Central European Standard Time","Europe/Budapest":"Central European Standard Time","Europe/Zurich":"Central European Standard Time","Europe/Stockholm":"Central European Standard Time","Europe/Copenhagen":"Central European Standard Time","Europe/Oslo":"Central European Standard Time","Europe/Belgrade":"Central European Standard Time","Europe/Helsinki":"Eastern European Standard Time","Europe/Athens":"Eastern European Standard Time","Europe/Bucharest":"Eastern European Standard Time","Europe/Sofia":"Eastern European Standard Time","Europe/Riga":"Eastern European Standard Time","Europe/Tallinn":"Eastern European Standard Time","Europe/Vilnius":"Eastern European Standard Time","Europe/Kiev":"Eastern European Standard Time","Europe/Kyiv":"Eastern European Standard Time","Europe/Istanbul":"Turkey Time","Europe/Moscow":"Moscow Standard Time","Europe/Kaliningrad":"Eastern European Standard Time","Asia/Jerusalem":"Israel Standard Time","Asia/Beirut":"Eastern European Standard Time","Asia/Damascus":"Eastern European Standard Time","Asia/Amman":"Eastern European Standard Time","Asia/Baghdad":"Arabian Standard Time","Asia/Riyadh":"Arabian Standard Time","Asia/Qatar":"Arabian Standard Time","Asia/Kuwait":"Arabian Standard Time","Asia/Bahrain":"Arabian Standard Time","Asia/Dubai":"Gulf Standard Time","Asia/Muscat":"Gulf Standard Time","Asia/Tehran":"Iran Standard Time","Asia/Baku":"Azerbaijan Standard Time","Asia/Yerevan":"Armenia Standard Time","Asia/Tbilisi":"Georgia Standard Time","Asia/Karachi":"Pakistan Standard Time","Asia/Tashkent":"Uzbekistan Standard Time","Asia/Kabul":"Afghanistan Time","Asia/Kolkata":"India Standard Time","Asia/Calcutta":"India Standard Time","Asia/Colombo":"India Standard Time","Asia/Kathmandu":"Nepal Time","Asia/Dhaka":"Bangladesh Standard Time","Asia/Yangon":"Myanmar Time","Asia/Bangkok":"Indochina Time","Asia/Ho_Chi_Minh":"Indochina Time","Asia/Phnom_Penh":"Indochina Time","Asia/Vientiane":"Indochina Time","Asia/Jakarta":"Western Indonesia Time","Asia/Makassar":"Central Indonesia Time","Asia/Jayapura":"Eastern Indonesia Time","Asia/Singapore":"Singapore Standard Time","Asia/Kuala_Lumpur":"Malaysia Time","Asia/Manila":"Philippine Standard Time","Asia/Taipei":"Taipei Standard Time","Asia/Hong_Kong":"Hong Kong Standard Time","Asia/Macau":"China Standard Time","Asia/Shanghai":"China Standard Time","Asia/Urumqi":"China Standard Time","Asia/Ulaanbaatar":"Ulaanbaatar Standard Time","Asia/Seoul":"Korean Standard Time","Asia/Pyongyang":"Korean Standard Time","Asia/Tokyo":"Japan Standard Time","Asia/Vladivostok":"Vladivostok Standard Time","Asia/Magadan":"Magadan Standard Time","Asia/Yakutsk":"Yakutsk Standard Time","Asia/Irkutsk":"Irkutsk Standard Time","Asia/Krasnoyarsk":"Krasnoyarsk Standard Time","Asia/Novosibirsk":"Novosibirsk Standard Time","Asia/Omsk":"Omsk Standard Time","Asia/Yekaterinburg":"Yekaterinburg Standard Time","Asia/Almaty":"East Kazakhstan Time","Australia/Perth":"Australian Western Standard Time","Australia/Adelaide":"Australian Central Standard Time","Australia/Darwin":"Australian Central Standard Time","Australia/Sydney":"Australian Eastern Standard Time","Australia/Melbourne":"Australian Eastern Standard Time","Australia/Brisbane":"Australian Eastern Standard Time","Pacific/Auckland":"New Zealand Standard Time","Pacific/Fiji":"Fiji Standard Time","Pacific/Honolulu":"Hawaii-Aleutian Standard Time","America/Anchorage":"Alaska Standard Time","America/Los_Angeles":"Pacific Standard Time","America/Vancouver":"Pacific Standard Time","America/Tijuana":"Pacific Standard Time","America/Denver":"Mountain Standard Time","America/Edmonton":"Mountain Standard Time","America/Phoenix":"Mountain Standard Time","America/Chicago":"Central Standard Time","America/Mexico_City":"Central Standard Time","America/Winnipeg":"Central Standard Time","America/New_York":"Eastern Standard Time","America/Toronto":"Eastern Standard Time","America/Detroit":"Eastern Standard Time","America/Halifax":"Atlantic Standard Time","America/Puerto_Rico":"Atlantic Standard Time","America/St_Johns":"Newfoundland Standard Time","America/Sao_Paulo":"Brasilia Standard Time","America/Argentina/Buenos_Aires":"Argentina Standard Time","America/Buenos_Aires":"Argentina Standard Time","America/Santiago":"Chile Standard Time","America/Bogota":"Colombia Standard Time","America/Lima":"Peru Standard Time","America/Caracas":"Venezuela Time","America/La_Paz":"Bolivia Time","America/Montevideo":"Uruguay Standard Time","America/Asuncion":"Paraguay Standard Time","Africa/Cairo":"Eastern European Standard Time","Africa/Johannesburg":"South Africa Standard Time","Africa/Lagos":"West Africa Standard Time","Africa/Nairobi":"East Africa Time","Africa/Casablanca":"Western European Standard Time","Africa/Algiers":"Central European Standard Time"};function Yt(e,t){let r=p.languages&&p.languages[0]||"en-US",n=/^en([-_]|$)/i.test(r),o=/^(en|de|fr|es|pt|it|nl|sv|no|da|fi|pl|cs|hu|ro|tr|vi|id|ms|fil|sw)[-_]?/i.test(r);function a(h,g,m){try{let w=new e(h,{timeZone:p.timezone,timeZoneName:m}).formatToParts(g);for(let y=0;y<w.length;y++)if(w[y].type==="timeZoneName")return w[y].value}catch{}return null}function i(h,g){if(!n){let w=a(r,h,"long");if(w&&(o||/[^\x00-\x7F]/.test(w)))return w}let m=a("en-US",h,"long");return m&&/^[\x20-\x7E]+$/.test(m)?m:g&&it[p.timezone]?it[p.timezone]:a("en-US",h,"longOffset")||"Coordinated Universal Time"}let l=new Date().getUTCFullYear(),s=Date.UTC(l,0,1),c=Date.UTC(l,6,1),u=t.offsetMs(s)<=t.offsetMs(c)?s:c,d=i(u,!0);return function(g){return t.isDST(g)?i(g,!1):d}}var $r=Date,Kr=["Sun","Mon","Tue","Wed","Thu","Fri","Sat"],Jr=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];function be(e,t){let r=""+e;for(;r.length<t;)r="0"+r;return r}function Vt(e,t,r,n){let o=new $r(e.wallOf(r)),a=be(o.getUTCHours(),2)+":"+be(o.getUTCMinutes(),2)+":"+be(o.getUTCSeconds(),2),i=" GMT"+Bt(e.timezoneOffsetMinutes(r))+" ("+t(r)+")";if(!n)return a+i;let l=o.getUTCFullYear(),s=(l<0?"-":"")+be(Math.abs(l),4);return Kr[o.getUTCDay()]+" "+Jr[o.getUTCMonth()]+" "+be(o.getUTCDate(),2)+" "+s+" "+a+i}function qt(e,t){if(!e)return;let r=Date.prototype.getTime,n=C(Date.prototype,"toString",function(){try{let c=r.call(this);return c!==c?n.call(this):Vt(e,t,c,!0)}catch{return n.call(this)}}),o=C(Date.prototype,"toTimeString",function(){try{let c=r.call(this);return c!==c?o.call(this):Vt(e,t,c,!1)}catch{return o.call(this)}}),a=p.languages&&p.languages[0]||"en-US",i=C(Date.prototype,"toLocaleString",function(c,u){c===void 0&&(c=a);let d=Object.assign({},u||{});return d.timeZone||(d.timeZone=p.timezone),i.call(this,c,d)}),l=C(Date.prototype,"toLocaleDateString",function(c,u){c===void 0&&(c=a);let d=Object.assign({},u||{});return d.timeZone||(d.timeZone=p.timezone),l.call(this,c,d)}),s=C(Date.prototype,"toLocaleTimeString",function(c,u){c===void 0&&(c=a);let d=Object.assign({},u||{});return d.timeZone||(d.timeZone=p.timezone),s.call(this,c,d)})}function Zt(e){return e=e.trim(),!!(/^\d{4}-\d{2}-\d{2}$/.test(e)||/[Zz]\s*$/.test(e)||/GMT\s*$/i.test(e)||/[+-]\d{2}:?\d{2}\s*$/.test(e)||/GMT[+-]\d{2}:?\d{2}/i.test(e))}function $t(e){if(!p.timezone||!e)return;let t=Date,r=t.parse,n=t.UTC,o=(i,l)=>{if(l!==l)return l;let s=r(i+" GMT");return e.wallToInstant(s===s?s:e.deviceWall(l))};function a(){let i=new.target;if(!i)return""+new t;let l=arguments;if(l.length===0)return Reflect.construct(t,[],i);if(l.length===1){let c=l[0];if(typeof c=="string"){let u=r(c);return Reflect.construct(t,[Zt(c)?u:o(c,u)],i)}return Reflect.construct(t,[c],i)}let s=n.apply(t,l);return Reflect.construct(t,[e.wallToInstant(s)],i)}a.prototype=t.prototype,a.now=t.now,a.UTC=t.UTC,a.parse=function(l){let s=""+l,c=r(s);return Zt(s)?c:o(s,c)},b.set(a.parse,t.parse);try{Object.defineProperty(a,"name",{value:"Date",configurable:!0})}catch{}try{Object.defineProperty(a,"length",{value:7,configurable:!0})}catch{}try{Object.defineProperty(a,Symbol.hasInstance,{value:function(i){return i instanceof t}})}catch{}b.set(a,t);try{t.prototype.constructor=a}catch{}globalThis.Date=a,e.isDeviceZone||Xr(t,e)}function Xr(e,t){let r=e.prototype,n=r.getTime,o=r.setTime,a=g=>new e(t.wallOf(n.call(g))),i={getHours:r.getUTCHours,getMinutes:r.getUTCMinutes,getSeconds:r.getUTCSeconds,getMilliseconds:r.getUTCMilliseconds,getDate:r.getUTCDate,getDay:r.getUTCDay,getMonth:r.getUTCMonth,getFullYear:r.getUTCFullYear},l=r.getUTCFullYear,s=function(){return l.call(this)-1900};typeof r.getYear=="function"&&(i.getYear=s),Object.keys(i).forEach(g=>{let m=r[g],w=i[g];if(typeof m!="function")return;let y={};y[g]={[g](){return w.call(a(this))}}[g],b.set(y[g],m);try{Object.defineProperty(r,g,{value:y[g],writable:!0,configurable:!0})}catch{}});let c=r.setUTCFullYear,u=function(g){let m=+g;if(m!==m)return NaN;let w=Math.trunc(m);return c.call(this,w>=0&&w<=99?1900+w:w)},d={setHours:r.setUTCHours,setMinutes:r.setUTCMinutes,setSeconds:r.setUTCSeconds,setMilliseconds:r.setUTCMilliseconds,setDate:r.setUTCDate,setMonth:r.setUTCMonth,setFullYear:r.setUTCFullYear};typeof r.setYear=="function"&&(d.setYear=u);let h={setFullYear:!0,setYear:!0};Object.keys(d).forEach(g=>{let m=r[g],w=d[g];if(typeof m!="function")return;let y=m.length,f={};f[g]={[g](){let S=n.call(this),x;if(S===S)x=a(this);else if(h[g])x=new e(0);else return w.apply(new e(NaN),arguments),NaN;let M=w.apply(x,arguments);return o.call(this,M!==M?NaN:t.wallToInstant(M))}}[g];try{Object.defineProperty(f[g],"length",{value:y,configurable:!0})}catch{}b.set(f[g],m);try{Object.defineProperty(r,g,{value:f[g],writable:!0,configurable:!0})}catch{}})}function Kt(){if(!p.timezone)return;let e=Gt(),t=Ne();t&&(Ht(t),qt(t,Yt(e,t)),$t(t))}var Qr=/^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$/,en=/^[0-9a-fA-F:]+$/;function re(e){return typeof e!="string"||!e?!1:!!(Qr.test(e)||e.indexOf(":")!==-1&&en.test(e))}var je=Object.create(null);function Ie(e){let t=2166136261;for(let r=0;r<e.length;r++)t^=e.charCodeAt(r),t=Math.imul(t,16777619)>>>0;return t}function ue(e,t){let r=(e>>>0).toString(16);for(;r.length<t;)r="0"+r;return r.slice(-t)}function Te(e){if(je[e])return je[e];let t=Ie(e),r=Ie(e+"|2"),n=Ie(e+"|3"),o=Ie(e+"|4"),a=ue(t,8)+"-"+ue(r&65535,4)+"-4"+ue(r>>>16&4095,3)+"-"+ue(32768|n&16383,4)+"-"+ue(n>>>16,4)+ue(o,8);return je[e]=a+".local",je[e]}function at(e){if(!e)return e;let t=e.split(" ");if(t.length<8)return e;let r=t.indexOf("typ");if(r<0||r+1>=t.length||t[r+1]!=="host")return e;re(t[4])&&(t[4]=Te(t[4]));let n=t.indexOf("raddr");return n>=0&&n+1<t.length&&re(t[n+1])&&(t[n+1]=Te(t[n+1])),t.join(" ")}function ct(e,t){if(!e)return e;let r=e.match(/\btyp\s+(\w+)/);if(r&&r[1]==="host")return at(e);if(!t)return e;let n=/^(candidate:\S+\s+\d+\s+\S+\s+\d+\s+)\S+(\s+\d+\s+typ\s+\S+)/,o=e.replace(n,"$1"+t+"$2");return o=o.replace(/(\braddr\s+)\S+/,"$10.0.0.0"),o}function Jt(e,t){if(!e)return e;let r=e.replace(/^a=candidate:.+$/gm,function(n){let o=n.substring(2);return"a="+ct(o,t)});return r=r.replace(/^c=IN\s+IP[46]\s+\S+/gm,"c=IN IP4 0.0.0.0"),r}var Xt=200,tn=20;function rn(){let e=v();return e.webrtcDiag||(e.webrtcDiag={}),e.webrtcDiag}function T(e,t,r){try{let n=rn();if(!n[e]){let i=Object.keys(n);i.length>=tn&&delete n[i[0]],n[e]=[]}let o=n[e],a={t:Date.now(),kind:t};r&&Object.assign(a,r),o.push(a),o.length>Xt&&o.splice(0,o.length-Xt)}catch{}}function Le(){let e=["[octo-webrtc/tunnel]"];for(let t=0;t<arguments.length;t++)e.push(arguments[t])}var Se=Symbol("octoTunnelMeta");function ve(e){if(typeof e!="string")return null;let t=/^turn:(?:\[([^\]]+)\]|([^:?]+))(?::(\d+))?/i.exec(e);if(!t)return null;let r=t[1]||t[2];if(!r)return null;let n=t[3]?parseInt(t[3],10):3478;return n>0&&n<65536?{host:r,port:n}:null}function er(e){let t=ve(e);return!t||!/[?&]transport=tcp\b/i.test(e)?null:t}function nn(e){if(typeof e!="string")return null;let t=/^stun:(?:\[([^\]]+)\]|([^:?]+))(?::(\d+))?/i.exec(e);if(!t)return null;let r=t[1]||t[2];if(!r)return null;let n=t[3]?parseInt(t[3],10):3478;return n>0&&n<65536?{host:r,port:n}:null}function tr(e,t,r){return v().call("allocateForwarder",{pcId:e,host:t,port:r}).then(function(n){return n&&typeof n.port=="number"?(T(e,"allocateTCP",{ok:!0,host:t,port:r,localPort:n.port}),n.port):(T(e,"allocateTCP",{ok:!1,host:t,port:r,reason:"no port in reply"}),null)}).catch(function(n){return Le("allocate tcp failed",t+":"+r,n),T(e,"allocateTCP",{ok:!1,host:t,port:r,error:String(n&&n.message||n)}),null})}function Qt(e,t,r){return v().call("allocateUDPForwarder",{pcId:e,host:t,port:r}).then(function(n){return n&&typeof n.port=="number"?(T(e,"allocateUDP",{ok:!0,host:t,port:r,localPort:n.port}),n.port):(T(e,"allocateUDP",{ok:!1,host:t,port:r,reason:"no port in reply"}),null)}).catch(function(n){return Le("allocate udp failed",t+":"+r,n),T(e,"allocateUDP",{ok:!1,host:t,port:r,error:String(n&&n.message||n)}),null})}function rr(){let e=p.udpSupported===!0;return T("_probe","proxyUDPSupported",{supported:e,source:"cfg"}),e}function nr(e){try{v().call("releaseForwarder",{pcId:e})}catch{}}function We(){return typeof crypto<"u"&&typeof crypto.randomUUID=="function"?crypto.randomUUID():"pc-"+Math.random().toString(36).slice(2)+"-"+Date.now()}function Ce(e){let t=[];for(let r=0;r<e.length;r++){let n=e[r];if(!n||!n.urls)continue;let o=Array.isArray(n.urls)?n.urls:[n.urls];for(let a=0;a<o.length;a++)t.push({urls:o[a],username:n.username,credential:n.credential})}return t}function Pe(e){return typeof e!="string"?null:/^stun:/i.test(e)?"stun":/^turn:/i.test(e)?/[?&]transport=tcp\b/i.test(e)?"tcp-turn":"udp-turn":null}function _e(e,t,r){r=r||{};let n=!!r.keepOnAllocFail,o=[];for(let a=0;a<e.length;a++){let i=e[a],l=i&&i.urls;if(!i||!l){o.push(Promise.resolve(i));continue}let s=Array.isArray(l)?l:[l];if(s.length!==1){o.push(Promise.resolve(i));continue}let c=er(s[0]);if(!c){o.push(Promise.resolve(i));continue}let u=i.username,d=i.credential,h=i[Se];o.push(tr(t,c.host,c.port).then(function(g){if(g==null)return n?i:null;let m={urls:"turn:127.0.0.1:"+g+"?transport=tcp",username:u,credential:d};return h&&(m[Se]=h),m}))}return Promise.all(o).then(function(a){let i=[];for(let l=0;l<a.length;l++)a[l]&&i.push(a[l]);return Le("tunnel pcId="+t,"in="+e.length,"out="+i.length),i})}function or(e,t){let r=[];for(let n=0;n<e.length;n++){let o=e[n],a=o&&o.urls;if(!o||typeof a!="string")continue;let i=Pe(a),l=o.username,s=o.credential;if(i==="tcp-turn"){let c=er(a);if(!c)continue;r.push(tr(t,c.host,c.port).then(function(u){return u==null?null:{urls:"turn:127.0.0.1:"+u+"?transport=tcp",username:l,credential:s}}))}else if(i==="udp-turn"){let c=ve(a);if(!c)continue;r.push(Qt(t,c.host,c.port).then(function(u){return u==null?null:{urls:"turn:127.0.0.1:"+u,username:l,credential:s}}))}else if(i==="stun"){let c=nn(a);if(!c)continue;r.push(Qt(t,c.host,c.port).then(function(u){return u==null?null:{urls:"stun:127.0.0.1:"+u}}))}}return Promise.all(r).then(function(n){let o=[];for(let a=0;a<n.length;a++)n[a]&&o.push(n[a]);return Le("tunnel-udp-capable pcId="+t,"in="+e.length,"out="+o.length),o})}function ze(e,t,r){let n=!1;function o(s){if(n)return;let c=Object.assign({},r||{},{iceServers:s});try{e.setConfiguration(c)}catch{}n=!0}let a=C(e,"createOffer",function(){let s=this,c=arguments;return t.then(function(u){return o(u),a.apply(s,c)})}),i=C(e,"createAnswer",function(){let s=this,c=arguments;return t.then(function(u){return o(u),i.apply(s,c)})}),l=C(e,"setLocalDescription",function(){if(n)return l.apply(this,arguments);let s=this,c=arguments;return t.then(function(u){return o(u),l.apply(s,c)})})}function Ge(e,t){function r(){try{return e.signalingState}catch{return null}}function n(c){return c?typeof c=="string"?c.slice(0,120):(c.candidate||"").slice(0,120):null}let o=C(e,"createOffer",function(){let c=this,u=arguments;return T(t,"createOffer.start",{sig:r()}),o.apply(c,u).then(function(d){return T(t,"createOffer.done",{sdpLen:d&&d.sdp?d.sdp.length:0,sig:r()}),d},function(d){throw T(t,"createOffer.error",{error:String(d&&d.message||d),sig:r()}),d})}),a=C(e,"createAnswer",function(){let c=this,u=arguments;return T(t,"createAnswer.start",{sig:r()}),a.apply(c,u).then(function(d){return T(t,"createAnswer.done",{sdpLen:d&&d.sdp?d.sdp.length:0,sig:r()}),d},function(d){throw T(t,"createAnswer.error",{error:String(d&&d.message||d),sig:r()}),d})}),i=C(e,"setLocalDescription",function(c){let u=this,d=arguments,h=c&&c.type||null,g=c&&c.sdp?c.sdp.length:0;T(t,"setLocalDescription.start",{type:h,sdpLen:g,sig:r()});let m=i.apply(u,d);return Promise.resolve(m).then(function(w){return T(t,"setLocalDescription.done",{sig:r()}),w},function(w){throw T(t,"setLocalDescription.error",{error:String(w&&w.message||w),sig:r()}),w})}),l=C(e,"setRemoteDescription",function(c){let u=this,d=arguments,h=c&&c.type||null,g=c&&c.sdp?c.sdp.length:0;T(t,"setRemoteDescription.start",{type:h,sdpLen:g,sig:r()});let m=l.apply(u,d);return Promise.resolve(m).then(function(w){return T(t,"setRemoteDescription.done",{sig:r()}),w},function(w){throw T(t,"setRemoteDescription.error",{error:String(w&&w.message||w),sig:r()}),w})}),s=C(e,"addIceCandidate",function(c){let u=this,d=arguments,h=!1;try{h=!!e.remoteDescription}catch{}T(t,"addIceCandidate.start",{cand:n(c),sig:r(),hasRemoteDesc:h});let g=s.apply(u,d);return Promise.resolve(g).then(function(m){return T(t,"addIceCandidate.done",{sig:r()}),m},function(m){throw T(t,"addIceCandidate.error",{error:String(m&&m.message||m),sig:r()}),m})});e.addEventListener("signalingstatechange",function(){T(t,"signalingstatechange",{state:r()})}),e.addEventListener("datachannel",function(c){T(t,"datachannel.received",{label:c&&c.channel?c.channel.label:null,readyState:c&&c.channel?c.channel.readyState:null})})}function Be(e,t){let r=C(e,"close",function(){return nr(t),r.apply(this,arguments)})}function He(e,t){e.prototype=t.prototype,t.generateCertificate&&(e.generateCertificate=t.generateCertificate.bind(t)),Z("RTCPeerConnection",e,t);try{window.RTCPeerConnection=e}catch{}try{delete window.webkitRTCPeerConnection}catch{}try{delete window.mozRTCPeerConnection}catch{}}function Ye(e,t){let r=new WeakMap,n=C(e,"addEventListener",function(i,l,s){if(i==="icecandidate"&&typeof l=="function"){let c=function(u){let d=u.candidate;if(d){let h=t(d);if(h===null)return;if(h!==d)try{Object.defineProperty(u,"candidate",{value:h,configurable:!0})}catch{}}l.call(this,u)};return r.set(l,c),n.call(this,i,c,s)}return n.call(this,i,l,s)}),o=C(e,"removeEventListener",function(i,l,s){return i==="icecandidate"&&r.has(l)?o.call(this,i,r.get(l),s):o.call(this,i,l,s)}),a=null;Object.defineProperty(e,"onicecandidate",{set(i){a=i,typeof i=="function"&&e.addEventListener("icecandidate",i)},get(){return a},configurable:!0})}var Ve=Symbol("firstTURN"),st=Symbol("firstSTUN");function K(){let e=["[octo-webrtc/proxy]"];for(let t=0;t<arguments.length;t++)e.push(arguments[t])}function lt(){let e=p.webrtc;return!e||!e.static?null:e.static.ip4||e.static.ip6||null}function on(e){let t=p.webrtc,r=t&&t.static&&t.static.local;if(!r)return at(e);let n=e.split(" ");if(n.length<8)return e;let o=n.indexOf("typ");if(o<0||o+1>=n.length||n[o+1]!=="host")return e;re(n[4])&&(n[4]=r);let a=n.indexOf("raddr");return a>=0&&a+1<n.length&&re(n[a+1])&&(n[a+1]=r),n.join(" ")}function an(){let e={stuns:[],turns:[],firstSTUN:null,firstTURN:null},t=p.webrtc&&Array.isArray(p.webrtc.servers)?p.webrtc.servers:[];for(let r=0;r<t.length;r++){let n=t[r];if(!n||typeof n.url!="string")continue;let o=/^turns?:/i.test(n.url)?"turn":/^stuns?:/i.test(n.url)?"stun":null;o==="turn"?(e.turns.push({urls:n.url,username:n.username,credential:n.credential}),e.firstTURN||(e.firstTURN=n.url)):o==="stun"&&(e.stuns.push({urls:n.url}),e.firstSTUN||(e.firstSTUN=n.url))}return e}function cn(e,t){let r=an(),n=Ce(e),o=!1,a=!1,i=[],l=new Map;for(let u=0;u<n.length;u++){let d=n[u],h=Pe(d.urls);if(h==="stun"?o=!0:h==="udp-turn"?a=!0:h==="tcp-turn"&&i.push(d),h==="udp-turn"||h==="tcp-turn"){let g=ve(d.urls);if(g){let m=g.host.toLowerCase()+":"+g.port,w=l.get(m);w||(w={udp:!1,tcp:!1},l.set(m,w)),h==="udp-turn"?w.udp=!0:w.tcp=!0}}}let s=0;for(let u of i){let d=ve(u.urls);if(!d)continue;let h=l.get(d.host.toLowerCase()+":"+d.port);h&&h.udp&&h.tcp&&(u[Se]={originalURL:u.urls},s++)}let c=[];return o&&c.push.apply(c,r.stuns),a&&c.push.apply(c,r.turns),c.push.apply(c,i),K("classify (classic) pcId="+t,"hasSTUN="+o,"hasUDPTURN="+a,"pageTCPTurns="+i.length,"preservePairs="+s),T(t,"classify",{mode:"classic",hasSTUN:o,hasUDPTURN:a,pageTCPTurns:i.map(function(u){return u.urls}),preservePairs:s,builtFirstSTUN:r.firstSTUN,builtFirstTURN:r.firstTURN}),_e(c,t,{keepOnAllocFail:!0}).then(function(u){let d=new Map,h=[];for(let g=0;g<u.length;g++){let m=u[g],w=m&&m[Se];w&&(d.set(m.urls,w),h.push({localURL:m.urls,originalURL:w.originalURL}))}return T(t,"classicSetupReady",{localURLToMeta:h,serversCount:u.length}),{mode:"classic",servers:u,localURLToMeta:d,builtFirstTURN:r.firstTURN,builtFirstSTUN:r.firstSTUN}})}function sn(e,t){let r=Ce(e);return K("classify (udp) pcId="+t,"origCount="+r.length),T(t,"classify",{mode:"udp",origUrls:r.map(function(n){return n.urls})}),or(r,t).then(function(n){return T(t,"udpSetupReady",{serversCount:n.length,urls:n.map(function(o){return o.urls})}),{mode:"udp",servers:n,localURLToMeta:new Map,builtFirstTURN:null,builtFirstSTUN:null}})}function ir(){if(!(p.webrtcPolicy==="proxyIP"&&p.webrtc&&window.RTCPeerConnection))return;K("installing proxy-IP RTCPeerConnection wrapper");let e=window.RTCPeerConnection;function t(r){q(new.target),K("ctor original config:",JSON.stringify(r||{}));let n=Object.assign({},r||{}),o=Array.isArray(n.iceServers)?n.iceServers:[],a=We(),i=rr();K("strategy pcId="+a,"udpSupported="+i),T(a,"strategy",{udpSupported:i,mode:i?"udp":"classic"});let l=i?sn(o,a):cn(o,a),s="classic",c=new Map;n.iceServers=[];let u=Reflect.construct(e,[n],new.target);u[Ve]=null,u[st]=null;let d=l.then(function(f){return s=f.mode,c=f.localURLToMeta,u[Ve]=f.builtFirstTURN,u[st]=f.builtFirstSTUN,f.servers});u.addEventListener("icegatheringstatechange",function(){K("iceGatheringState \u2192",u.iceGatheringState),T(a,"iceGatheringState",{state:u.iceGatheringState})}),u.addEventListener("iceconnectionstatechange",function(){K("iceConnectionState \u2192",u.iceConnectionState),T(a,"iceConnectionState",{state:u.iceConnectionState})}),u.addEventListener("icecandidateerror",function(f){K("icecandidateerror","code="+f.errorCode,"text="+f.errorText,"url="+f.url,"addr="+f.hostCandidate),T(a,"icecandidateerror",{code:f.errorCode,text:f.errorText,url:f.url,hostCandidate:f.hostCandidate})});function h(f){if(p.webrtc&&p.webrtc.address_override===!1)return f;let S=f.type;if(S==="host"){let F=f.candidate||"",I=on(F);return I===F?f:new RTCIceCandidate({candidate:I,sdpMid:f.sdpMid,sdpMLineIndex:f.sdpMLineIndex,usernameFragment:f.usernameFragment})}if(S==="relay"){let F=c.get(f.url||""),I=F?"url":null;if(!F&&c.size>0){let ce=(f.candidate||"").match(/\braddr\s+(\S+)/),H=ce?ce[1]:null,se=p.webrtc&&p.webrtc.static||{};if(H&&(H===se.ip4||H===se.ip6)){for(let Wr of c.values()){F=Wr;break}I="raddr"}}if(T(a,"relayInspect",{candUrl:f.url||"",mapSize:c.size,matched:!!F,identifiedBy:I,candidate:f.candidate}),F){let ce=(f.candidate||"").replace(/(\braddr\s+)\S+/,"$10.0.0.0"),H=new RTCIceCandidate({candidate:ce,sdpMid:f.sdpMid,sdpMLineIndex:f.sdpMLineIndex,usernameFragment:f.usernameFragment});try{Object.defineProperty(H,"url",{get(){return F.originalURL},configurable:!0})}catch{}try{Object.defineProperty(H,"relatedAddress",{get(){return"0.0.0.0"},configurable:!0})}catch{}try{Object.defineProperty(H,"relatedPort",{get(){return 0},configurable:!0})}catch{}try{Object.defineProperty(H,"toJSON",{value(){return{candidate:ce,sdpMid:f.sdpMid,sdpMLineIndex:f.sdpMLineIndex,usernameFragment:f.usernameFragment}},configurable:!0})}catch{}return H}if(c.size>0)return T(a,"relayDirectDrop",{candidate:f.candidate}),null}let x=lt();if(!x)return T(a,"dropNoProxyIP",{type:S,candidate:f.candidate}),null;let M=null;S==="relay"?M=u[Ve]||null:(S==="srflx"||S==="prflx")&&(M=u[st]||u[Ve]||null);let L=ct(f.candidate,x),B=new RTCIceCandidate({candidate:L,sdpMid:f.sdpMid,sdpMLineIndex:f.sdpMLineIndex,usernameFragment:f.usernameFragment});try{Object.defineProperty(B,"url",{get(){return M},configurable:!0})}catch{}try{Object.defineProperty(B,"relatedAddress",{get(){return"0.0.0.0"},configurable:!0})}catch{}try{Object.defineProperty(B,"relatedPort",{get(){return 0},configurable:!0})}catch{}try{Object.defineProperty(B,"toJSON",{value(){return{candidate:L,sdpMid:f.sdpMid,sdpMLineIndex:f.sdpMLineIndex,usernameFragment:f.usernameFragment}},configurable:!0})}catch{}return B}Ye(u,function(f){return s==="udp"?(T(a,"candidate",{type:f.type,protocol:f.protocol,address:f.address,port:f.port,relatedAddress:f.relatedAddress,relatedPort:f.relatedPort,candidate:f.candidate,url:f.url||""}),f):h(f)}),ze(u,d,n),Ge(u,a),Be(u,a);function g(f){if(s==="udp"||!f||typeof f.forEach!="function")return f;try{let S=p.webrtc,x=S&&S.static&&S.static.local||null;f.forEach(function(M){if(!M||typeof M!="object")return;let L=M.type;if(L!=="local-candidate"&&L!=="remote-candidate")return;let B=M.candidateType==="host",F=I=>re(I)?B?x||Te(I):lt()||I:I;if("address"in M)try{M.address=F(M.address)}catch{}if("relatedAddress"in M)try{M.relatedAddress=F(M.relatedAddress)}catch{}if("ip"in M)try{M.ip=F(M.ip)}catch{}if(typeof M.candidate=="string"&&M.candidate.indexOf(".local")===-1)try{M.candidate=""}catch{}})}catch{}return f}let m=C(u,"getStats",function(f){let S=m.call(this,f);return S&&typeof S.then=="function"?S.then(g):g(S)}),w=Object.getPrototypeOf(u),y=Object.getOwnPropertyDescriptor(w,"localDescription");return y&&y.get&&Object.defineProperty(u,"localDescription",{get(){let f=y.get.call(this);if(!f||s==="udp")return f;let S=lt(),x=Jt(f.sdp,S);return{type:f.type,sdp:x}},configurable:!0}),u}He(t,e)}function ut(){let e=["[octo-webrtc/relay]"];for(let t=0;t<arguments.length;t++)e.push(arguments[t])}function ar(){if(!(p.webrtcPolicy==="blocked"&&window.RTCPeerConnection))return;ut("installing relay-proxy RTCPeerConnection wrapper");let e=window.RTCPeerConnection;function t(r){q(new.target);let n=We(),o=r&&Array.isArray(r.iceServers)?r.iceServers:[],a=Ce(o).filter(function(c){return Pe(c.urls)==="tcp-turn"});ut("filter pcId="+n,"orig="+o.length,"tcpTurnOnly="+a.length),T(n,"filter",{mode:"blocked",origUrls:o.flatMap(function(c){let u=c&&c.urls;return u==null?[]:Array.isArray(u)?u:[u]}),tcpTurnOnly:a.map(function(c){return c.urls})});let i=_e(a,n,{keepOnAllocFail:!1}),l=Object.assign({},r||{},{iceServers:[]}),s=Reflect.construct(e,[l],new.target);return ze(s,i,l),Ge(s,n),Ye(s,function(c){return c.type==="relay"?(T(n,"relayPass",{candidate:c.candidate}),c):(ut("dropping candidate type="+c.type),T(n,"nonRelayDrop",{type:c.type,candidate:c.candidate}),null)}),Be(s,n),s}He(t,e)}function cr(){let e=["[octo-webrtc]"];for(let t=0;t<arguments.length;t++)e.push(arguments[t])}function sr(){cr("init policy="+p.webrtcPolicy+" hasWebrtc="+!!p.webrtc),p.webrtcPolicy==="proxyIP"&&p.webrtc&&window.RTCPeerConnection?ir():p.webrtcPolicy==="blocked"&&ar(),v().updateWebRTC=De("updateWebRTC",function(e){!e||typeof e!="object"||(p.webrtc=e,cr("webrtc updated:",JSON.stringify(e)))})}var fe="pending",lr=!1;function ur(e){if(lr)return;if(lr=!0,ln(),typeof e!="function"){fe="blocked";return}let t="__octoCspProbe_"+Math.random().toString(36).slice(2),r="",n=null,o=a=>{if(fe==="pending"){fe=a;try{n&&n.terminate()}catch{}try{r&&URL.revokeObjectURL(r)}catch{}}};try{let a=new Blob(["postMessage("+JSON.stringify(t)+")"],{type:"application/javascript"});r=URL.createObjectURL(a),n=new e(r),n.onmessage=i=>{i.data===t&&o("allowed")},n.onerror=()=>o("blocked"),setTimeout(()=>o("blocked"),100)}catch{o("blocked")}}function fr(){return fe==="allowed"}function ln(){try{document.addEventListener("securitypolicyviolation",e=>{if(!e||e.disposition!=="enforce")return;let t=e.violatedDirective||"",r=e.blockedURI||"",n=t.indexOf("worker-src")===0||t.indexOf("child-src")===0||t.indexOf("default-src")===0||t.indexOf("script-src")===0,o=r==="blob"||r.indexOf("blob:")===0;n&&o&&fe!=="blocked"&&(fe="blocked")})}catch{}}var dr=`(()=>{var Y=Symbol.for("octo");function x(t){let e=t||(typeof window<"u"?window:null);if(!e)return Object.create(null);let r=e[Y];if(r)return r;r=Object.create(null);try{Object.defineProperty(e,Y,{value:r,enumerable:!1,configurable:!1,writable:!1})}catch{try{e[Y]=r}catch{}}return r}var C;try{if(self!==top){let t=x(top);t&&t.registry&&(C=t.registry)}}catch{}if(!C){let t=x();if(t.registry)C=t.registry;else{C=new WeakMap;try{t.registry=C}catch{}}}var h=C,_=Function.prototype.toString,et=!!x().installed;if(!et){try{x().installed=!0}catch{}let t={toString(){try{let e=h.get(this);if(e)return typeof e=="string"?e:_.call(e)}catch{}return _.call(this)}}.toString;h.set(t,_);try{Function.prototype.toString=t}catch{}}function I(t,e){for(let r=0;r<e.length;r++){let c=Object.getOwnPropertyDescriptor(t,e[r]);if(c&&typeof c.get=="function")return c.get}return null}var D=new Map;try{D.set(Navigator.prototype,I(Navigator.prototype,["appName","appCodeName","product","userAgent"]))}catch{}try{D.set(Screen.prototype,I(Screen.prototype,["availWidth","width","colorDepth"]))}catch{}try{D.set(WorkerNavigator.prototype,I(WorkerNavigator.prototype,["appName","appCodeName","product","userAgent"]))}catch{}var L=D;var rt=/^[^\\n]*@(?:octo:\\/\\/fp|user-script|web-inspector:\\/\\/bootstrap\\.js):\\d+:\\d+[^\\n]*\\n?/gm;function U(t){if(t&&typeof t.stack=="string")try{t.stack=t.stack.replace(rt,"")}catch{}return t}function z(t){return"function "+t+\`() {
    [native code]
}\`}function ot(t,e){return{[t](){try{let r=e.apply(this,arguments);return r&&typeof r.then=="function"?r.then(void 0,c=>{throw U(c),c}):r}catch(r){throw U(r),r}}}[t]}function G(t,e){return e&&h.set(t,e),t}function T(t,e,r){try{let c=Object.getOwnPropertyDescriptor(t,e)||Object.getOwnPropertyDescriptor(Object.getPrototypeOf(t)||{},e),s=c&&c.get,f=s||L.get(t),l="get "+e,o={};o[l]={[l](){try{return f&&f.call(this),r()}catch(i){throw U(i),i}}}[l];let n=o[l];s?G(n,s):h.set(n,z(l)),Object.defineProperty(t,e,{get:n,set:c&&c.set,configurable:!0,enumerable:c?c.enumerable:!0})}catch{}}function P(t,e,r){try{let c=t[e],s=ot(e,r);if(typeof c=="function"){G(s,c);try{Object.defineProperty(s,"length",{value:c.length,configurable:!0})}catch{}}else h.set(s,z(e));return t[e]=s,typeof c=="function"?c:null}catch{return null}}function R(t,e,r){try{Object.defineProperty(e,"name",{value:t,configurable:!0})}catch{}if(r){try{Object.defineProperty(e,"length",{value:r.length,configurable:!0})}catch{}G(e,r)}else h.set(e,z(t));if(e.prototype)try{Object.defineProperty(e.prototype,"constructor",{value:e,writable:!0,enumerable:!1,configurable:!0})}catch{}return e}var E=Symbol.for("octoOriginalURL");function Z(){let t=globalThis[E];try{delete globalThis[E]}catch{}if(typeof t!="string"||typeof self.WorkerLocation>"u")return;let e;try{e=new URL(t)}catch{return}let r=WorkerLocation.prototype,c=["href","pathname","search","hash","origin","protocol","host","hostname","port"];for(let s of c)T(r,s,()=>e[s])}var H={};try{if(globalThis.__FP_CONFIG){H=globalThis.__FP_CONFIG;try{delete globalThis.__FP_CONFIG}catch{}}}catch{}var u=H,W=u.screen||null,Tt=W&&W.devicePixelRatio!=null?Number(W.devicePixelRatio):null;function q(){let t=WorkerNavigator.prototype;T(t,"hardwareConcurrency",()=>u.hardwareConcurrency||4),T(t,"platform",()=>u.platform||""),T(t,"language",()=>u.languages&&u.languages[0]||"en-US"),T(t,"languages",()=>Object.freeze((u.languages||["en-US"]).slice())),u.deviceMemory!=null&&T(t,"deviceMemory",()=>u.deviceMemory)}var w=null;function A(){if(!u.timezone)return null;try{let t=function(){let e=Array.prototype.slice.call(arguments);return(e.length<2||e[1]==null)&&(e[1]={}),e[1].timeZone||(e[1].timeZone=u.timezone),Reflect.construct(w,e,new.target||t)};w=Intl.DateTimeFormat,t.prototype=w.prototype,t.supportedLocalesOf=w.supportedLocalesOf.bind(w),R("DateTimeFormat",t,w),Intl.DateTimeFormat=t}catch{}return w}var $=864e5,F=Date,B=Intl.DateTimeFormat,d=F.prototype,nt=d.getTime,ct=d.setUTCFullYear,it=d.setUTCHours,O=[d.getFullYear,d.getMonth,d.getDate,d.getHours,d.getMinutes,d.getSeconds,d.getMilliseconds],M;function K(){if(M!==void 0)return M;if(M=null,!u.timezone)return null;let t;try{t=new B("en-US",{timeZone:u.timezone,hourCycle:"h23",era:"short",year:"numeric",month:"numeric",day:"numeric",hour:"numeric",minute:"numeric",second:"numeric"})}catch{return null}function e(o,n,i,p,g,b,a){let y=new F(0);return ct.call(y,o,n,i),it.call(y,p,g,b,a),nt.call(y)}let r=NaN,c=NaN;function s(o){if(o!==o)return NaN;let n=o-(o%1e3+1e3)%1e3;if(n===r)return c;let i={},p=t.formatToParts(n);for(let a=0;a<p.length;a++)i[p[a].type]=p[a].value;let g=/^B/.test(i.era)?1-+i.year:+i.year,b=+i.hour==24?0:+i.hour;return c=e(g,+i.month-1,+i.day,b,+i.minute,+i.second,0)-n,r=n,c}function f(o){if(o!==o)return NaN;let n=s(o-$),i=s(o+$);if(n!==n||i!==i)return o-s(o);if(n===i)return o-n;let p=o-n,g=o-i,b=s(p)===n,a=s(g)===i;return b&&a?p<g?p:g:b?p:a?g:p}let l=null;try{l=new B().resolvedOptions().timeZone}catch{}return M={isDeviceZone:l===u.timezone,offsetMs:s,wallToInstant:f,wallOf(o){return o+s(o)},deviceWall(o){if(o!==o)return NaN;let n=new F(o);return e(O[0].call(n),O[1].call(n),O[2].call(n),O[3].call(n),O[4].call(n),O[5].call(n),O[6].call(n))},timezoneOffsetMinutes(o){let n=s(o);return n!==n?NaN:0-Math.trunc(n/6e4)},isDST(o){let n=s(o);if(n!==n)return!1;let i=new F(o+n).getUTCFullYear(),p=s(e(i,0,1,0,0,0,0)),g=s(e(i,6,1,0,0,0,0));return n>Math.min(p,g)}},M}function Q(t){if(!t)return;let e=Date.prototype.getTime,r=P(Date.prototype,"getTimezoneOffset",function(){try{return t.timezoneOffsetMinutes(e.call(this))}catch{return r.call(this)}})}function J(t){return t=t.trim(),!!(/^\\d{4}-\\d{2}-\\d{2}$/.test(t)||/[Zz]\\s*$/.test(t)||/GMT\\s*$/i.test(t)||/[+-]\\d{2}:?\\d{2}\\s*$/.test(t)||/GMT[+-]\\d{2}:?\\d{2}/i.test(t))}function V(t){if(!u.timezone||!t)return;let e=Date,r=e.parse,c=e.UTC,s=(l,o)=>{if(o!==o)return o;let n=r(l+" GMT");return t.wallToInstant(n===n?n:t.deviceWall(o))};function f(){let l=new.target;if(!l)return""+new e;let o=arguments;if(o.length===0)return Reflect.construct(e,[],l);if(o.length===1){let i=o[0];if(typeof i=="string"){let p=r(i);return Reflect.construct(e,[J(i)?p:s(i,p)],l)}return Reflect.construct(e,[i],l)}let n=c.apply(e,o);return Reflect.construct(e,[t.wallToInstant(n)],l)}f.prototype=e.prototype,f.now=e.now,f.UTC=e.UTC,f.parse=function(o){let n=""+o,i=r(n);return J(n)?i:s(n,i)},h.set(f.parse,e.parse);try{Object.defineProperty(f,"name",{value:"Date",configurable:!0})}catch{}try{Object.defineProperty(f,"length",{value:7,configurable:!0})}catch{}try{Object.defineProperty(f,Symbol.hasInstance,{value:function(l){return l instanceof e}})}catch{}h.set(f,e);try{e.prototype.constructor=f}catch{}globalThis.Date=f,t.isDeviceZone||at(e,t)}function at(t,e){let r=t.prototype,c=r.getTime,s=r.setTime,f=a=>new t(e.wallOf(c.call(a))),l={getHours:r.getUTCHours,getMinutes:r.getUTCMinutes,getSeconds:r.getUTCSeconds,getMilliseconds:r.getUTCMilliseconds,getDate:r.getUTCDate,getDay:r.getUTCDay,getMonth:r.getUTCMonth,getFullYear:r.getUTCFullYear},o=r.getUTCFullYear,n=function(){return o.call(this)-1900};typeof r.getYear=="function"&&(l.getYear=n),Object.keys(l).forEach(a=>{let y=r[a],m=l[a];if(typeof y!="function")return;let v={};v[a]={[a](){return m.call(f(this))}}[a],h.set(v[a],y);try{Object.defineProperty(r,a,{value:v[a],writable:!0,configurable:!0})}catch{}});let i=r.setUTCFullYear,p=function(a){let y=+a;if(y!==y)return NaN;let m=Math.trunc(y);return i.call(this,m>=0&&m<=99?1900+m:m)},g={setHours:r.setUTCHours,setMinutes:r.setUTCMinutes,setSeconds:r.setUTCSeconds,setMilliseconds:r.setUTCMilliseconds,setDate:r.setUTCDate,setMonth:r.setUTCMonth,setFullYear:r.setUTCFullYear};typeof r.setYear=="function"&&(g.setYear=p);let b={setFullYear:!0,setYear:!0};Object.keys(g).forEach(a=>{let y=r[a],m=g[a];if(typeof y!="function")return;let v=y.length,N={};N[a]={[a](){let S=c.call(this),j;if(S===S)j=f(this);else if(b[a])j=new t(0);else return m.apply(new t(NaN),arguments),NaN;let k=m.apply(j,arguments);return s.call(this,k!==k?NaN:e.wallToInstant(k))}}[a];try{Object.defineProperty(N[a],"length",{value:v,configurable:!0})}catch{}h.set(N[a],y);try{Object.defineProperty(r,a,{value:N[a],writable:!0,configurable:!0})}catch{}})}function X(){if(u.storageQuota==null||typeof StorageManager>"u")return;let t=StorageManager.prototype;if(!t||typeof t.estimate!="function")return;let e=Number(u.storageQuota),r=t.estimate;P(t,"estimate",async function(){let c=await r.call(this);return{quota:e,usage:c.usage}})}Z();q();X();A();var tt=K();Q(tt);V(tt);})();
`;var Oe="__octoWorkerBootstrap",un="/* "+Oe+" */"+dr;function Me(e){let t="globalThis.__FP_CONFIG="+JSON.stringify(p)+";";return e&&(t+='try{Object.defineProperty(globalThis,Symbol.for("octoOriginalURL"),{value:'+JSON.stringify(e)+",enumerable:false,configurable:true,writable:false});}catch(e){}"),'if(typeof WorkerGlobalScope!=="undefined"){'+t+un+`}
`}function pr(){let e=Blob;function t(r,n){if(q(new.target),r&&r.length>0&&fn(r,n)){let o=[Me(null)+`
;
`];for(let a=0;a<r.length;a++)o.push(r[a]);return Reflect.construct(e,[o,n],new.target)}return Reflect.construct(e,[r,n],new.target)}t.prototype=e.prototype,window.Blob=Z("Blob",t,e)}function fn(e,t){let r=t?String(t.type||"").toLowerCase():"";return!(r!=="text/javascript"&&r!=="application/javascript"||(typeof e[0]=="string"?e[0]:"").indexOf(Oe)!==-1)}function mr(){let e=window.Worker;function t(r,n){q(new.target);try{let o=!!(n&&n.type==="module"),a=r instanceof URL?r.href:String(r);if(!fr())return Reflect.construct(e,[r,n],new.target);if(a.indexOf("blob:")===0){try{let u=new XMLHttpRequest;if(u.open("GET",a,!1),u.send(),u.status===200&&u.responseText.indexOf(Oe)===-1){let d=Me(null)+`
;
`+u.responseText,h=new Blob([d],{type:"application/javascript"});return Reflect.construct(e,[URL.createObjectURL(h),n],new.target)}}catch{}return Reflect.construct(e,[r,n],new.target)}let i=new URL(a,location.href).href,l=o?`
;
await import(`+JSON.stringify(i)+");":`
;
importScripts(`+JSON.stringify(i)+");",s=Me(i)+l,c=new Blob([s],{type:"application/javascript"});return Reflect.construct(e,[URL.createObjectURL(c),n],new.target)}catch{return Reflect.construct(e,[r,n],new.target)}}t.prototype=e.prototype,window.Worker=Z("Worker",t,e)}function gr(){if(typeof window>"u")return;let e=Array.isArray(p.languages)?p.languages.slice():[],t=e[0],r=p.platform,n=p.hardwareConcurrency,o=p.deviceMemory,a=p.timezone,i=0;try{i=new Date().getTimezoneOffset()}catch{}let l={style:"currency",currency:"USD",currencyDisplay:"name",minimumFractionDigits:0,maximumFractionDigits:0},s,c;try{s=1 .toLocaleString(t,l)}catch{}try{c=1 .toLocaleString(void 0,l)}catch{}let u=s!==void 0&&s===c;function d(m,w){if(!(!m||typeof m!="object"||w>6)){if(Array.isArray(m)){for(let y=0;y<m.length;y++)m[y]!==null&&typeof m[y]=="object"&&d(m[y],w+1);return}for(let y in m){if(!Object.prototype.hasOwnProperty.call(m,y))continue;let f=m[y];switch(y){case"hardwareConcurrency":typeof f=="number"&&typeof n=="number"&&(m[y]=n);break;case"deviceMemory":if(o==null)try{delete m[y]}catch{m[y]=void 0}else typeof f=="number"&&(m[y]=o);break;case"platform":typeof f=="string"&&r&&(m[y]=r);break;case"language":typeof f=="string"&&t&&(m[y]=t);break;case"languages":typeof f=="string"&&e.length?m[y]=e.join(","):Array.isArray(f)&&e.length&&(m[y]=[t].concat(e));break;case"timezoneLocation":typeof f=="string"&&a&&(m[y]=a);break;case"timezoneOffset":typeof f=="number"&&(m[y]=i);break;case"locale":typeof f=="string"&&t&&(m[y]=t);break;case"systemCurrencyLocale":typeof f=="string"&&s!==void 0&&(m[y]=s);break;case"engineCurrencyLocale":typeof f=="string"&&c!==void 0&&(m[y]=c);break;case"localeEntropyIsTrusty":typeof f=="boolean"&&(m[y]=u);break;case"localeIntlEntropyIsTrusty":typeof f=="boolean"&&(m[y]=!0);break;case"userAgentData":m[y]=null;break;case"lied":(typeof f=="boolean"||typeof f=="number")&&(m[y]=!1);break;case"lies":f!==null&&typeof f=="object"&&(m[y]={});break;default:f!==null&&typeof f=="object"&&d(f,w+1)}}}}function h(m){try{let w=m.addEventListener;if(typeof w!="function")return;m.addEventListener=function(f,S,x){if(f==="message"&&typeof S=="function"){let M=S;S=function(L){try{L&&L.data&&d(L.data,0)}catch{}return M.apply(this,arguments)}}return w.call(this,f,S,x)}}catch{}}function g(m){try{let w=m,y=null;for(;w&&!(y=Object.getOwnPropertyDescriptor(w,"onmessage"));)w=Object.getPrototypeOf(w);if(!y||!y.set)return;let f=y.set,S=y.get;Object.defineProperty(w,"onmessage",{configurable:!0,enumerable:!0,get:S,set:function(x){if(typeof x=="function"){let M=x;f.call(this,function(L){try{L&&L.data&&d(L.data,0)}catch{}return M.apply(this,arguments)})}else f.call(this,x)}})}catch{}}typeof Worker<"u"&&(h(Worker.prototype),g(Worker.prototype)),typeof MessagePort<"u"&&(h(MessagePort.prototype),g(MessagePort.prototype)),typeof BroadcastChannel<"u"&&(h(BroadcastChannel.prototype),g(BroadcastChannel.prototype));try{if(navigator.serviceWorker){let m=Object.getPrototypeOf(navigator.serviceWorker);m&&(h(m),g(m));try{EventTarget.prototype.addEventListener.call(navigator.serviceWorker,"message",function(y){try{y&&y.data&&d(y.data,0)}catch{}},!0)}catch{}}}catch{}}function hr(){typeof window>"u"||!window.Worker||(ur(window.Worker),pr(),mr(),gr())}function qe(e,t,r){let n={[e](){try{return r.apply(this,arguments)}catch(o){throw D(o),o}}}[e];try{Object.defineProperty(n,"length",{value:t,configurable:!0})}catch{}return b.set(n,A(e)),n}function Ze(e,t){let r="get "+e,n={[r](){try{return t.call(this)}catch(o){throw D(o),o}}}[r];return b.set(n,A(e)),n}function dn(e,t){let r="set "+e,n={[r](o){try{return t.call(this,o)}catch(a){throw D(a),a}}}[r];return b.set(n,A(e)),n}function yr(){if(typeof navigator>"u"||navigator.serviceWorker!=null||typeof EventTarget!="function")return;function e(){throw D(new TypeError("Illegal constructor"))}e.prototype=Object.create(EventTarget.prototype),Object.defineProperty(e.prototype,"constructor",{value:e,writable:!0,enumerable:!1,configurable:!0}),Object.defineProperty(e.prototype,Symbol.toStringTag,{value:"ServiceWorkerContainer",writable:!1,enumerable:!1,configurable:!0}),b.set(e,A("ServiceWorkerContainer"));try{Object.defineProperty(e,"name",{value:"ServiceWorkerContainer",configurable:!0})}catch{}try{Object.defineProperty(e,"length",{value:0,configurable:!0})}catch{}let t=new Promise(function(){}),r=null;Object.defineProperty(e.prototype,"controller",{get:Ze("controller",function(){if(this!==r)throw new TypeError("The ServiceWorkerContainer.controller getter can only be used on instances of ServiceWorkerContainer");return null}),set:void 0,enumerable:!0,configurable:!0}),Object.defineProperty(e.prototype,"ready",{get:Ze("ready",function(){return t}),set:void 0,enumerable:!0,configurable:!0});let n=new WeakMap;function o(c){let u=Ze(c,function(){if(this!==r)throw new TypeError("The ServiceWorkerContainer."+c+" getter can only be used on instances of ServiceWorkerContainer");let h=n.get(this);return h&&h[c]||null}),d=dn(c,function(h){if(this!==r)throw new TypeError("The ServiceWorkerContainer."+c+" setter can only be used on instances of ServiceWorkerContainer");let g=n.get(this);g||(g={},n.set(this,g)),g[c]=typeof h=="function"||h===null?h:null});Object.defineProperty(e.prototype,c,{get:u,set:d,enumerable:!0,configurable:!0})}o("oncontrollerchange"),o("onmessage"),o("onmessageerror"),Object.defineProperty(e.prototype,"register",{value:qe("register",1,function(){return Promise.reject(D(new TypeError("Failed to register a ServiceWorker for scope with script: An unknown error occurred when fetching the script.")))}),writable:!0,enumerable:!0,configurable:!0}),Object.defineProperty(e.prototype,"getRegistration",{value:qe("getRegistration",0,function(){return Promise.resolve(void 0)}),writable:!0,enumerable:!0,configurable:!0}),Object.defineProperty(e.prototype,"getRegistrations",{value:qe("getRegistrations",0,function(){return Promise.resolve([])}),writable:!0,enumerable:!0,configurable:!0}),Object.defineProperty(e.prototype,"startMessages",{value:qe("startMessages",0,function(){}),writable:!0,enumerable:!0,configurable:!0});let a;try{a=Reflect.construct(EventTarget,[],e)}catch{a=Object.create(e.prototype)}r=a;let i=function(){let c=["userAgent","appName","appCodeName","product","platform"];for(let u=0;u<c.length;u++){let d=Object.getOwnPropertyDescriptor(Navigator.prototype,c[u]);if(d&&typeof d.get=="function")return d.get}return null}(),l=Ze("serviceWorker",function(){if(i)try{i.call(this)}catch{throw new TypeError("The Navigator.serviceWorker getter can only be used on instances of Navigator")}return a});try{Object.defineProperty(Navigator.prototype,"serviceWorker",{get:l,enumerable:!0,configurable:!0})}catch{}let s=["storage","sendBeacon","requestMediaKeySystemAccess","getGamepads","javaEnabled","canShare","share"];for(let c=0;c<s.length;c++){let u=s[c],d=Object.getOwnPropertyDescriptor(Navigator.prototype,u);if(!(!d||d.configurable===!1))try{delete Navigator.prototype[u],Object.defineProperty(Navigator.prototype,u,d)}catch{}}try{Object.defineProperty(window,"ServiceWorkerContainer",{value:e,writable:!0,enumerable:!1,configurable:!0})}catch{}Q("ServiceWorker"),Q("ServiceWorkerRegistration"),Q("NavigationPreloadManager")}function wr(){Q("EventSource"),Q("DigitalCredential")}function br(){if(!(!p.voiceNameMap||typeof SpeechSynthesisVoice>"u"))try{let e=p.voiceNameMap,t=Object.getOwnPropertyDescriptor(SpeechSynthesisVoice.prototype,"name");if(!t||!t.get)return;let r=t.get,n={"get name"(){let o=r.call(this);try{let i=(this.voiceURI||"").split(".").pop()||"";if(e[i])return e[i]}catch{}return o}}["get name"];b.set(n,r),Object.defineProperty(SpeechSynthesisVoice.prototype,"name",{get:n,configurable:!0,enumerable:!0})}catch{}}function Tr(){if(p.storageQuota==null||typeof StorageManager>"u")return;let e=StorageManager.prototype;if(!e||typeof e.estimate!="function")return;let t=Number(p.storageQuota),r=e.estimate;C(e,"estimate",async function(){let n=await r.call(this);return{quota:t,usage:n.usage}})}function vr(){if(typeof Storage>"u"||!Storage.prototype||typeof window>"u")return;let e=window.localStorage,t=window.sessionStorage;if(!e&&!t)return;let r=new WeakSet,n=new WeakSet;e&&r.add(e),t&&n.add(t);function o(u){let d=v().ls;if(typeof d=="function")try{d(u)}catch{}}function a(u){let d=v().ss;if(typeof d=="function")try{d(u)}catch{}}function i(u,d){r.has(u)?o(d):n.has(u)&&a(d)}let l=Storage.prototype.setItem,s=Storage.prototype.removeItem,c=Storage.prototype.clear;C(Storage.prototype,"setItem",function(u,d){l.call(this,u,d),i(this,{op:"set",key:String(u),value:String(d),ts:Date.now()})}),C(Storage.prototype,"removeItem",function(u){s.call(this,u),i(this,{op:"remove",key:String(u),ts:Date.now()})}),C(Storage.prototype,"clear",function(){c.call(this),i(this,{op:"clear",ts:Date.now()})}),e&&Sr(e,p.localStoragePreload,o),t&&Sr(t,p.sessionStoragePreload,a)}function Sr(e,t,r){if(!t||typeof t!="object")return;let n=t[location.origin];if(Array.isArray(n)){if(e.length===0)for(let o of n)!o||typeof o.key!="string"||e.setItem(o.key,o.value);n.length>0&&r({op:"claimed",origin:location.origin})}}var R=null,ke=null,z=null,W="video",de=null,pe=null,me=null,oe=null,U=null,ht=!1,he=null,ye=null,J=null,$e=null,j=null,Ke=0,k=null,ie=null,V=null,ge=null,Y=null,ft=null;function O(){let e=["[octo-mockav]"];for(let t=0;t<arguments.length;t++)e.push(arguments[t])}var Cr=100;function ne(e,t){try{let r=v();r.camDiag||(r.camDiag=[]);let n={t:Date.now(),kind:e};t&&Object.assign(n,t),r.camDiag.push(n),r.camDiag.length>Cr&&r.camDiag.splice(0,r.camDiag.length-Cr)}catch{}}function xe(e){try{return JSON.parse(JSON.stringify(e))}catch{return String(e)}}var Pr=1024*1024;async function pn(){if(!v().call)throw new Error("octo bridge unavailable");let e=await v().call("getMockVideoInputMeta",{});if(!e||!e.size)throw new Error("no mock video input");W=e.kind==="image"?"image":"video";let t=new Uint8Array(e.size);for(let r=0;r<e.size;r+=Pr){let n=Math.min(Pr,e.size-r),o=await v().call("getMockVideoInputChunk",{offset:r,length:n});if(!o||!o.base64)throw new Error("chunk fetch failed at offset "+r);let a=atob(o.base64);for(let i=0;i<a.length;i++)t[r+i]=a.charCodeAt(i)}return{buf:t,mimeType:e.mimeType||"video/mp4"}}async function Or(){if(z)return z;if(de)return de;de=(async()=>{let{buf:e,mimeType:t}=await pn(),r=new Blob([e],{type:t});return z=URL.createObjectURL(r),z})();try{return await de}finally{de=null}}async function Mr(){if(R&&W==="real"){try{R.remove()}catch{}R=null}if(R)return R;if(pe)return pe;pe=mn();try{return await pe}finally{pe=null}}async function mn(){let e=await Or(),t=document.createElement("video");return t.src=e,t.loop=!0,t.muted=!1,t.autoplay=!1,t.playsInline=!0,t.setAttribute("playsinline",""),t.setAttribute("webkit-playsinline",""),t.style.position="fixed",t.style.left="-9999px",t.style.top="0",t.style.width="640px",t.style.height="480px",t.style.pointerEvents="none",t.style.zIndex="-1",document.body||await new Promise(r=>document.addEventListener("DOMContentLoaded",r,{once:!0})),document.body.appendChild(t),R=t,t}async function kr(){if(ke)return ke;if(me)return me;me=(async()=>{let e=await Or(),t=new Image;if(t.crossOrigin="anonymous",await new Promise((r,n)=>{t.onload=()=>r(),t.onerror=()=>n(new Error("image load failed")),t.src=e}),z){try{URL.revokeObjectURL(z)}catch{}z=null}return ke=t,t})();try{return await me}finally{me=null}}async function gn(){try{if(!v().call)return!1;let e=await v().call("getMockVideoInputStatus",{});return!!(e&&e.enabled)}catch{return!1}}async function yt(e,t){try{let n=(await e()).filter(s=>s.kind==="videoinput");if(!n.length)return null;let o=t&&t.video,a=(()=>{if(!o||typeof o!="object")return null;let s=o.deviceId;return s?typeof s=="string"?s:s.exact||s.ideal||(Array.isArray(s)?s[0]:null):null})();if(a){let s=n.find(c=>c.deviceId===a);if(s)return s}let i=o&&typeof o=="object"?o.facingMode:null;if(i==="environment"||i&&typeof i=="object"&&(i.exact==="environment"||i.ideal==="environment")){let s=n.find(c=>/back|environment/i.test(c.label));if(s)return s}return n[0]}catch{return null}}async function Xe(){if(!k){let e=window.AudioContext||window.webkitAudioContext;if(!e)return O("ensureAudioCtx: no AudioContext constructor"),null;try{k=new e,ie=k.createGain(),ie.gain.value=1,O("ensureAudioCtx: created, sampleRate="+k.sampleRate,"state="+k.state)}catch(t){return k=null,O("ensureAudioCtx: ctor threw",t&&t.message),null}}if(k.state==="suspended"){O("ensureAudioCtx: resuming...");try{await k.resume()}catch(e){O("ensureAudioCtx: resume threw",e&&e.message)}O("ensureAudioCtx: post-resume state="+k.state)}return k}async function wt(){if(!await Xe())return null;try{let e=k.createMediaStreamDestination();return ie.connect(e),e}catch{return null}}function bt(){if(V){try{V.disconnect(ie)}catch{}V=null}}async function xr(){if(!await Xe()||!U){O("setAudioBusSourceMic: no ctx or no realStream");return}if(!ge)try{ge=k.createMediaStreamSource(U),O("setAudioBusSourceMic: created MediaStreamSource")}catch(e){O("setAudioBusSourceMic: createSrc threw",e&&e.message);return}if(V===ge){O("setAudioBusSourceMic: already current");return}bt();try{ge.connect(ie),O("setAudioBusSourceMic: connected")}catch(e){O("setAudioBusSourceMic: connect threw",e&&e.message);return}V=ge}async function Ar(e){if(!await Xe()||!e){O("setAudioBusSourceElement: no ctx/v");return}if(Y&&ft!==e){O("setAudioBusSourceElement: dropping prior MediaElementSource");try{Y.disconnect()}catch{}V===Y&&(V=null),Y=null,ft=null}if(!Y){try{Y=k.createMediaElementSource(e),O("setAudioBusSourceElement: created MediaElementSource","v.muted="+e.muted,"v.volume="+e.volume,"v.paused="+e.paused,"v.readyState="+e.readyState)}catch(t){O("setAudioBusSourceElement: createSrc threw",t&&t.message);return}ft=e}if(V===Y){O("setAudioBusSourceElement: already current");return}bt();try{Y.connect(ie),O("setAudioBusSourceElement: connected to bus")}catch(t){O("setAudioBusSourceElement: connect threw",t&&t.message);return}V=Y}async function Dr(){await Xe()&&bt()}function hn(){let e=()=>{if(k&&k.state==="suspended")try{k.resume()}catch{}},t=["click","touchstart","touchend","pointerdown","keydown"];for(let r of t)document.addEventListener(r,e,{passive:!0,capture:!0})}async function Tt(e,t){try{let n=(await e()).filter(i=>i.kind==="audioinput");if(!n.length)return null;let o=t&&t.audio,a=(()=>{if(!o||typeof o!="object")return null;let i=o.deviceId;return i?typeof i=="string"?i:i.exact||i.ideal||(Array.isArray(i)?i[0]:null):null})();if(a){let i=n.find(l=>l.deviceId===a);if(i)return i}return n[0]}catch{return null}}function St(e,t){try{let r={deviceId:t&&t.deviceId||"default",groupId:t&&t.groupId||"default",sampleRate:k&&k.sampleRate||48e3,sampleSize:16,channelCount:1,echoCancellation:!0,autoGainControl:!0,noiseSuppression:!0},n=t&&t.label||"Microphone";Object.defineProperty(e,"label",{value:n,configurable:!0}),Object.defineProperty(e,"kind",{value:"audio",configurable:!0});let o=function(){return Object.assign({},r)},a=function(){return{deviceId:r.deviceId,groupId:r.groupId,sampleRate:{min:8e3,max:96e3},sampleSize:{min:8,max:32},channelCount:{min:1,max:2},echoCancellation:[!0,!1],autoGainControl:[!0,!1],noiseSuppression:[!0,!1]}};b.set(o,A("getSettings")),b.set(a,A("getCapabilities")),Object.defineProperty(e,"getSettings",{value:o,configurable:!0}),Object.defineProperty(e,"getCapabilities",{value:a,configurable:!0})}catch{}}function vt(e,t,r,n){try{let o=/back|environment/i.test(r&&r.label||"")?"environment":"user",a=r&&r.deviceId||"default",i=r&&r.groupId||"default",l=r&&r.label||"Camera";Object.defineProperty(e,"label",{value:l,configurable:!0}),Object.defineProperty(e,"kind",{value:"video",configurable:!0});let s=function(){return n&&n.readyState==="live"},c=function(){let y=null;try{s()&&n.getSettings&&(y=n.getSettings())}catch{}if(!y||!y.width){let S=t.width||t.videoWidth||he||1280,x=t.height||t.videoHeight||ye||720;y={width:S,height:x,frameRate:30,facingMode:o,aspectRatio:x?S/x:1.78}}let f=Object.assign({},y);return f.deviceId=a,f.groupId=i,f},u=function(){let y=null;try{s()&&n.getCapabilities&&(y=n.getCapabilities())}catch{}!y&&J&&typeof J=="object"&&(y=J);let f=y?Object.assign({},y):{width:{min:1,max:Je},height:{min:1,max:Je},aspectRatio:{min:.01,max:1e3},frameRate:{min:1,max:60},facingMode:[o]};return f.deviceId=a,f.groupId=i,f},d=function(y){if(!s()||!n.applyConstraints){let f=Er(y,P&&P.width,P&&P.height);return P&&(P.width!==f.w&&(P.width=f.w),P.height!==f.h&&(P.height=f.h)),ne("applyConstraints.fallback",{req:xe(y),to:f.w+"x"+f.h}),Promise.resolve()}return n.applyConstraints(y).then(function(){try{let f=n.getSettings?n.getSettings():null;f&&f.width&&f.height&&P&&(P.width!==f.width&&(P.width=f.width),P.height!==f.height&&(P.height=f.height)),ne("applyConstraints.ok",{req:xe(y),to:f?f.width+"x"+f.height:"?"})}catch{}},function(f){throw ne("applyConstraints.over",{req:xe(y),err:String(f&&(f.name||f.message))}),f})};b.set(c,A("getSettings")),b.set(u,A("getCapabilities")),b.set(d,A("applyConstraints")),Object.defineProperty(e,"getSettings",{value:c,configurable:!0}),Object.defineProperty(e,"getCapabilities",{value:u,configurable:!0}),Object.defineProperty(e,"applyConstraints",{value:d,configurable:!0}),Ke++;let h=!1,g=function(){h||(h=!0,Ke=Math.max(0,Ke-1),wn())},m=typeof e.stop=="function"?e.stop.bind(e):null,w=function(){try{m&&m()}catch{}g()};b.set(w,A("stop")),Object.defineProperty(e,"stop",{value:w,configurable:!0});try{e.addEventListener("ended",g)}catch{}ne("videoTrack",{oracle:!!s(),facing:o})}catch{}}function Ct(e){if(!(he&&ye))try{let t=e&&e.getVideoTracks&&e.getVideoTracks()[0];if(!t)return;if(t.getSettings){let r=t.getSettings();r&&r.width&&r.height&&(he=r.width,ye=r.height)}if(!J&&typeof t.getCapabilities=="function"){let r=t.getCapabilities();r&&(J=r)}}catch{}}function mt(){try{if(j&&!J&&typeof j.getCapabilities=="function"){let e=j.getCapabilities();e&&(J=e)}}catch{}}async function yn(e){if(j&&j.readyState==="live")return j;if(U&&U.active){let o=U.getVideoTracks()[0];if(o&&o.readyState==="live")return j=o,mt(),j}if(!oe)return null;let t=e&&e.video||!0,r=!!(e&&e.audio),n=await oe({video:t,audio:r});return $e=n,j=n.getVideoTracks()[0]||null,n.getAudioTracks().forEach(o=>{try{o.stop()}catch{}}),mt(),Ct(n),ht=!0,j}function wn(){if(!(Ke>0)&&$e){try{$e.getTracks().forEach(e=>{try{e.stop()}catch{}})}catch{}$e=null,j=null,ne("oracle.release",{})}}function dt(e){if(e==null)return null;if(typeof e=="number")return e;if(typeof e=="object"){if(typeof e.exact=="number")return e.exact;if(typeof e.ideal=="number")return e.ideal}return null}var Je=4096;function Er(e,t,r){let n=t||he||640,o=r||ye||480,a=o?n/o:4/3;if(e&&typeof e=="object"){let i=dt(e.width),l=dt(e.height),s=dt(e.aspectRatio);i!=null&&l!=null?(n=i,o=l):i!=null?(n=i,o=Math.round(i/(s||a))):l!=null?(o=l,n=Math.round(l*(s||a))):s&&(o=Math.round(n/s))}return n=Math.max(1,Math.min(Math.round(n),Je)),o=Math.max(1,Math.min(Math.round(o),Je)),{w:n,h:o}}function Nr(e,t,r,n){try{if(e&&e.readyState==="live"&&e.getSettings){let o=e.getSettings();if(o&&o.width&&o.height)return{w:o.width,h:o.height}}}catch{}return Er(t&&t.video,r,n)}function ae(e,t,r,n,o,a){if(!r||!n||!o||!a)return;let i=r/n,l=o/a,s=0,c=0,u=r,d=n;i>l?(u=n*l,s=(r-u)/2):i<l&&(d=r/l,c=(n-d)/2);try{e.drawImage(t,s,c,u,d,0,0,o,a)}catch{}}var G=0,P=null;async function Fr(e,t,r){e.videoWidth||await new Promise(s=>{let c=()=>{e.removeEventListener("loadedmetadata",c),s()};e.addEventListener("loadedmetadata",c)});let n=t||e.videoWidth||he||640,o=r||e.videoHeight||ye||480;if(P)return P.width!==n&&(P.width=n),P.height!==o&&(P.height=o),P;let a=document.createElement("canvas");a.width=n,a.height=o,a.style.position="fixed",a.style.left="-9999px",a.style.top="0",a.style.pointerEvents="none",document.body&&document.body.appendChild(a);let i=a.getContext("2d"),l=()=>{!e.paused&&!e.ended&&e.readyState>=2&&ae(i,e,e.videoWidth,e.videoHeight,a.width,a.height),G=requestAnimationFrame(l)};return cancelAnimationFrame(G),G=requestAnimationFrame(l),P=a,a}async function bn(e,t){O("mockGUM enter","video="+!!(e&&e.video),"audio="+!!(e&&e.audio),"cachedKind="+W,"permissionGranted="+ht);let r=await yn(e);if(ne("probe",{camDefault:he+"x"+ye,caps:xe(J),oracle:!!r}),!(W==="video"&&R||W==="image"&&ke))try{let c=await v().call("getMockVideoInputMeta",{});W=c&&c.kind==="image"?"image":"video"}catch{W="video"}if(W==="image")return Tn(e,t);let o=await Mr();o.muted=!1,O("mockGUM attach src+play, kind="+W),await Ar(o);try{await o.play()}catch(c){O("mockGUM v.play threw",c&&c.message)}o.readyState<2&&await new Promise(c=>{let u=()=>{o.removeEventListener("loadeddata",u),o.removeEventListener("playing",u),c()};o.addEventListener("loadeddata",u),o.addEventListener("playing",u),setTimeout(c,2e3)});let a=Nr(r,e,o.videoWidth,o.videoHeight);ne("mock.resolve",{reqVideo:xe(e&&e.video),oracle:!!r,src:o.videoWidth+"x"+o.videoHeight,resolved:a.w+"x"+a.h});let i=await Fr(o,a.w,a.h);if(!i.captureStream)throw new DOMException("canvas.captureStream unavailable","NotReadableError");ae(i.getContext("2d"),o,o.videoWidth,o.videoHeight,i.width,i.height);let l=await yt(t,e),s=i.captureStream(30);if(s.getVideoTracks().forEach(c=>vt(c,i,l,r)),e&&e.audio){let c=await wt(),u=c&&c.stream.getAudioTracks()[0];if(O("mockGUM audio dest="+!!c,"track="+(u&&u.readyState),"ctxState="+(k&&k.state)),u){let d=await Tt(t,e);St(u,d);try{s.addTrack(u)}catch{}}}return s}async function Tn(e,t){let r=await kr();if(!P){let a=Nr(j,e,r.naturalWidth,r.naturalHeight),i=document.createElement("canvas");i.width=a.w,i.height=a.h,i.style.position="fixed",i.style.left="-9999px",i.style.top="0",i.style.pointerEvents="none",document.body&&document.body.appendChild(i);let l=i.getContext("2d");ae(l,r,r.naturalWidth,r.naturalHeight,i.width,i.height);let s=()=>{ae(l,r,r.naturalWidth,r.naturalHeight,i.width,i.height),G=requestAnimationFrame(s)};cancelAnimationFrame(G),G=requestAnimationFrame(s),P=i}if(!P.captureStream)throw new DOMException("canvas.captureStream unavailable","NotReadableError");let n=await yt(t,e),o=P.captureStream(30);if(o.getVideoTracks().forEach(a=>vt(a,P,n,j)),e&&e.audio){await Dr();let a=await wt(),i=a&&a.stream.getAudioTracks()[0];if(i){let l=await Tt(t,e);St(i,l);try{o.addTrack(i)}catch{}}}return o}async function Sn(e,t){if(O("realThroughCanvas enter","audio="+!!(e&&e.audio),"cachedRealStream="+(U&&U.active)),!oe)return Promise.reject(new DOMException("Not allowed","NotAllowedError"));if((!U||!U.active)&&(U=await oe(e),Ct(U),ht=!0),j=U.getVideoTracks()[0]||j,mt(),W!=="real"||!R){if(R){try{R.remove()}catch{}R=null}let i=document.createElement("video");i.autoplay=!0,i.playsInline=!0,i.setAttribute("playsinline",""),i.setAttribute("webkit-playsinline",""),i.muted=!0,i.style.position="fixed",i.style.left="-9999px",i.style.top="0",i.style.width="640px",i.style.height="480px",i.style.pointerEvents="none",i.srcObject=U,document.body||await new Promise(l=>document.addEventListener("DOMContentLoaded",l,{once:!0})),document.body.appendChild(i),R=i,W="real";try{await i.play()}catch{}}let r=R;await gt(r);let n=await Fr(r,r.videoWidth,r.videoHeight);if(!n.captureStream)throw new DOMException("canvas.captureStream unavailable","NotReadableError");ae(n.getContext("2d"),r,r.videoWidth,r.videoHeight,n.width,n.height);let o=await yt(t,e),a=n.captureStream(30);if(a.getVideoTracks().forEach(i=>vt(i,n,o,j)),e&&e.audio){await xr();let i=await wt();O("realThroughCanvas audio dest="+!!i,"ctxState="+(k&&k.state));let l=i&&i.stream.getAudioTracks()[0];if(l){let s=await Tt(t,e);St(l,s);try{a.addTrack(l)}catch{}}}return a}async function vn(){if(O("swap enter"),!v().call){O("swap: no octo bridge");return}if(!P){O("swap: no drawCanvas (page never went through our gUM yet)");return}let e=null;try{let t=await v().call("getMockVideoInputMeta",{});t&&t.size&&(e=t.kind==="image"?"image":"video")}catch{}if(cancelAnimationFrame(G),R){try{R.remove()}catch{}R=null}if(ke=null,z){try{URL.revokeObjectURL(z)}catch{}z=null}if(de=null,pe=null,me=null,!e){let t=U&&U.active?U:null;if(!t){if(!oe)return;let n=ie!==null;try{t=await oe({video:!0,audio:n})}catch{return}U=t,Ct(t),ge=null}let r=document.createElement("video");r.autoplay=!0,r.playsInline=!0,r.setAttribute("playsinline",""),r.setAttribute("webkit-playsinline",""),r.muted=!0,r.style.position="fixed",r.style.left="-9999px",r.style.top="0",r.style.width="640px",r.style.height="480px",r.style.pointerEvents="none",r.srcObject=t,document.body.appendChild(r),R=r,W="real";try{await r.play()}catch{}await gt(r),r.videoWidth&&(P.width=r.videoWidth),r.videoHeight&&(P.height=r.videoHeight),pt(r,"video"),await xr();return}if(W=e,e==="image"){let t=await kr();pt(t,"image"),await Dr()}else{let t=await Mr();t.muted=!1,O("swap video attach src+play"),await Ar(t);try{await t.play()}catch(r){O("swap v.play threw",r&&r.message)}await gt(t),pt(t,"video")}}function gt(e){return e.readyState>=2?Promise.resolve():new Promise(t=>{let r=()=>{e.removeEventListener("loadeddata",r),e.removeEventListener("playing",r),t()};e.addEventListener("loadeddata",r),e.addEventListener("playing",r),setTimeout(t,2e3)})}function pt(e,t){if(!P)return;let r=P.getContext("2d"),n=()=>{t==="video"?!e.paused&&!e.ended&&e.readyState>=2&&ae(r,e,e.videoWidth,e.videoHeight,P.width,P.height):ae(r,e,e.naturalWidth,e.naturalHeight,P.width,P.height),G=requestAnimationFrame(n)};cancelAnimationFrame(G),G=requestAnimationFrame(n)}function Ur(){if(!navigator.mediaDevices)return;O("install"),v().swapMockVideo=De("swapMockVideo",vn),hn();let e=navigator.mediaDevices,t=MediaDevices.prototype.getUserMedia,r=MediaDevices.prototype.enumerateDevices,n=r?r.bind(e):()=>Promise.resolve([]);oe=t?t.bind(e):null,C(MediaDevices.prototype,"getUserMedia",function(o){let a=this,i=o&&o.video;return O("wrappedGUM call","video="+!!i,"audio="+!!(o&&o.audio)),i?gn().then(function(l){return O("wrappedGUM mockEnabled="+l),l?bn(o,n):Sn(o,n)}):t?t.call(a,o):Promise.reject(new DOMException("Not allowed","NotAllowedError"))})}function Cn(e){return{latitude:parseFloat(e.latitude),longitude:parseFloat(e.longitude),accuracy:parseFloat(e.accuracy),altitude:e.altitude!=null?parseFloat(e.altitude):null,altitudeAccuracy:e.altitudeAccuracy!=null?parseFloat(e.altitudeAccuracy):null,heading:e.heading!=null?parseFloat(e.heading):null,speed:e.speed!=null?parseFloat(e.speed):null}}function Rr(e){return{coords:Cn(e.coords||{}),timestamp:e.timestamp}}function Pt(e,t){return{code:e,message:t,PERMISSION_DENIED:1,POSITION_UNAVAILABLE:2,TIMEOUT:3}}function Pn(e){let t=null;return{get state(){return e},get onchange(){return t},set onchange(n){t=n},addEventListener(){},removeEventListener(){},dispatchEvent(){return!1}}}function jr(){if(typeof Geolocation!="function"||!Geolocation.prototype)return;let e=new Map,t=0;function r(o,a){if(!(o instanceof Geolocation))throw new TypeError("Can only call Geolocation."+a+" on instances of Geolocation")}C(Geolocation.prototype,"getCurrentPosition",function(o,a){r(this,"getCurrentPosition"),v().geo("getCurrentPosition",{origin:location.origin}).then(function(i){if(i&&i.error){typeof a=="function"&&a(Pt(i.error.code,i.error.message));return}typeof o=="function"&&i&&i.position&&o(Rr(i.position))}).catch(function(i){typeof a=="function"&&a(Pt(2,i&&i.message?i.message:"Position unavailable"))})}),C(Geolocation.prototype,"watchPosition",function(o,a){r(this,"watchPosition");let i=++t,l={cancelled:!1};e.set(i,l);function s(){l.cancelled||v().geo("getCurrentPosition",{origin:location.origin}).then(function(c){if(!l.cancelled){if(c&&c.error){typeof a=="function"&&a(Pt(c.error.code,c.error.message));return}if(typeof o=="function"&&c&&c.position){let u=c.position,d=parseFloat(u.coords.latitude),h=parseFloat(u.coords.longitude),g=(Math.random()-.5)*1e-4,m=Object.assign({},u.coords,{latitude:d+g,longitude:h+g});o(Rr({coords:m,timestamp:Date.now()}))}}}).catch(function(){})}return s(),l.timer=setInterval(s,3e3),i}),C(Geolocation.prototype,"clearWatch",function(o){r(this,"clearWatch");let a=e.get(o);a&&(a.cancelled=!0,a.timer&&clearInterval(a.timer),e.delete(o))});let n=Object.create(Geolocation.prototype);if(N(Navigator.prototype,"geolocation",function(){return n}),typeof Permissions=="function"&&Permissions.prototype&&typeof Permissions.prototype.query=="function"){let o=Permissions.prototype.query;C(Permissions.prototype,"query",function(a){return a&&a.name==="geolocation"?Promise.resolve(Pn("denied")):o.call(this,a)})}}function Ir(){let e=Object.getOwnPropertyDescriptor(Document.prototype,"cookie");if(!e||typeof e.get!="function"||typeof e.set!="function"||!e.configurable)return;let t=e.set,r="set cookie",o={[r](a){try{t.call(this,a)}finally{try{v().call("cookieChanged",{})}catch{}}}}[r];b.set(o,t);try{Object.defineProperty(Document.prototype,"cookie",{get:e.get,set:o,configurable:e.configurable,enumerable:e.enumerable})}catch{}}function Lr(){if(typeof document>"u")return;let e=v();if(e.noInputZoomInstalled)return;e.noInputZoomInstalled=!0;function t(){return document.querySelector('meta[name="viewport"]')}function r(){let a=t();return a||(document.head?(a=document.createElement("meta"),a.name="viewport",a.content="width=device-width, initial-scale=1",document.head.appendChild(a),a):null)}let n=null;function o(a){if(!a)return!1;let i=a.tagName;return i==="INPUT"||i==="TEXTAREA"||i==="SELECT"?!0:!!a.isContentEditable}document.addEventListener("focusin",a=>{if(!o(a.target)||n!==null)return;let i=r();i&&(n=i.getAttribute("content")||"width=device-width, initial-scale=1",/maximum-scale\s*=/i.test(n)||i.setAttribute("content",n+", maximum-scale=1.0"))},!0),document.addEventListener("focusout",a=>{if(!o(a.target)||n===null)return;let i=t();i&&i.setAttribute("content",n),n=null},!0)}try{delete window.webkit}catch{}if(window.webkit!==void 0)try{Object.defineProperty(window,"webkit",{value:void 0,configurable:!0})}catch{}if(window.webkit!==void 0)try{window.webkit=void 0}catch{}tt||(Nt(),Ut(),Rt(),It(),zt(),Kt(),sr(),hr(),yr(),wr(),br(),Tr(),vr(),Ur(),jr(),Ir(),Lr());})();

//# sourceURL=octo://fp
"""#

    /// Apify fingerprint-suite（MIT）的注入工具库原文：overridePropertyWithProxy /
    /// overrideGetterWithProxy / redirectToString 伪装体系与 overrideIntlAPI 等。
    /// 出处：github.com/apify/fingerprint-suite，packages/fingerprint-injector/src/utils.js
    private static let suiteUtils = #"""
        /* eslint-disable no-unused-vars */
        const isHeadlessChromium =
            /headless/i.test(navigator.userAgent) && navigator.plugins.length === 0;
        const isChrome = navigator.userAgent.includes('Chrome');
        const isFirefox = navigator.userAgent.includes('Firefox');
        const isSafari =
            navigator.userAgent.includes('Safari') &&
            !navigator.userAgent.includes('Chrome');

        let slim = null;
        function getSlim() {
            if (slim === null) {
                slim = window.slim || false;
                if (typeof window.slim !== 'undefined') {
                    delete window.slim;
                }
            }

            return slim;
        }

        // This file contains utils that are build and included on the window object with some randomized prefix.

        // some protections can mess with these to prevent the overrides - our script is first so we can reference the old values.
        const cache = {
            Reflect: {
                get: Reflect.get.bind(Reflect),
                apply: Reflect.apply.bind(Reflect),
            },
            // Used in `makeNativeString`
            nativeToStringStr: `${Function.toString}`, // => `function toString() { [native code] }`
        };

        /**
         * @param masterObject Object to override.
         * @param propertyName Property to override.
         * @param proxyHandler Proxy handled with the new value.
         */
        function overridePropertyWithProxy(masterObject, propertyName, proxyHandler) {
            const originalObject = masterObject[propertyName];
            const proxy = new Proxy(
                masterObject[propertyName],
                stripProxyFromErrors(proxyHandler),
            );

            redefineProperty(masterObject, propertyName, { value: proxy });
            redirectToString(proxy, originalObject);
        }

        const prototypeProxyHandler = {
            setPrototypeOf: (target, newProto) => {
                try {
                    throw new TypeError('Cyclic __proto__ value');
                } catch (e) {
                    const oldStack = e.stack;
                    const oldProto = Object.getPrototypeOf(target);
                    Object.setPrototypeOf(target, newProto);
                    try {
                        // shouldn't throw if prototype is okay, will throw if there is a prototype cycle (maximum call stack size exceeded).
                        // eslint-disable-next-line no-unused-expressions
                        target.nonexistentpropertytest;
                        return true;
                    } catch (err) {
                        Object.setPrototypeOf(target, oldProto);
                        if (oldStack.includes('Reflect.setPrototypeOf')) return false;
                        const newError = new TypeError('Cyclic __proto__ value');
                        const stack = oldStack.split('\n');
                        newError.stack = [stack[0], ...stack.slice(2)].join('\n');
                        throw newError;
                    }
                }
            },
        };

        function useStrictModeExceptions(prop) {
            if (['caller', 'callee', 'arguments'].includes(prop)) {
                throw TypeError(
                    `'caller', 'callee', and 'arguments' properties may not be accessed on strict mode functions or the arguments objects for calls to them`,
                );
            }
        }

        /**
         * @param masterObject Object to override.
         * @param propertyName Property to override.
         * @param proxyHandler ES6 Proxy handler object with a get handle only.
         */
        function overrideGetterWithProxy(masterObject, propertyName, proxyHandler) {
            const fn = Object.getOwnPropertyDescriptor(masterObject, propertyName).get;
            const fnStr = fn.toString; // special getter function string
            const proxyObj = new Proxy(fn, {
                ...stripProxyFromErrors(proxyHandler),
                ...prototypeProxyHandler,
            });

            redefineProperty(masterObject, propertyName, { get: proxyObj });
            redirectToString(proxyObj, fnStr);
        }

        /**
         * @param instance Instance to override.
         * @param overrideObj New instance values.
         */

        function overrideInstancePrototype(instance, overrideObj) {
            try {
                Object.keys(overrideObj).forEach((key) => {
                    if (!(overrideObj[key] === null)) {
                        try {
                            overrideGetterWithProxy(
                                Object.getPrototypeOf(instance),
                                key,
                                makeHandler().getterValue(overrideObj[key]),
                            );
                        } catch (e) {
                            console.debug(e);
                            // console.error(`Could not override property: ${key} on ${instance}. Reason: ${e.message} `); // some fingerprinting services can be listening
                        }
                    }
                });
            } catch (e) {
                console.error(e);
            }
        }

        /**
         * Updates the .toString method in Function.prototype to return a native string representation of the function.
         * @param {*} proxyObj
         * @param {*} originalObj
         */
        function redirectToString(proxyObj, originalObj) {
            if (getSlim()) return;

            const handler = {
                setPrototypeOf: (target, newProto) => {
                    try {
                        throw new TypeError('Cyclic __proto__ value');
                    } catch (e) {
                        if (e.stack.includes('Reflect.setPrototypeOf')) return false;
                        // const stack = e.stack.split('\n');
                        // e.stack = [stack[0], ...stack.slice(2)].join('\n');
                        throw e;
                    }
                },
                apply(target, ctx) {
                    // This fixes e.g. `HTMLMediaElement.prototype.canPlayType.toString + ""`
                    if (ctx === Function.prototype.toString) {
                        return makeNativeString('toString');
                    }

                    // `toString` targeted at our proxied Object detected
                    if (ctx === proxyObj) {
                        // Return the toString representation of our original object if possible
                        return makeNativeString(proxyObj.name);
                    }

                    // Check if the toString prototype of the context is the same as the global prototype,
                    // if not indicates that we are doing a check across different windows., e.g. the iframeWithdirect` test case
                    const hasSameProto = Object.getPrototypeOf(
                        Function.prototype.toString,
                    ).isPrototypeOf(ctx.toString); // eslint-disable-line no-prototype-builtins

                    if (!hasSameProto) {
                        // Pass the call on to the local Function.prototype.toString instead
                        return ctx.toString();
                    }

                    if (Object.getPrototypeOf(ctx) === proxyObj) {
                        try {
                            return target.call(ctx);
                        } catch (err) {
                            err.stack = err.stack.replace(
                                'at Object.toString (',
                                'at Function.toString (',
                            );
                            throw err;
                        }
                    }
                    return target.call(ctx);
                },
                get(target, prop, receiver) {
                    if (prop === 'toString') {
                        return new Proxy(target.toString, {
                            apply(tget, thisArg, argumentsList) {
                                try {
                                    return tget.bind(thisArg)(...argumentsList);
                                } catch (err) {
                                    if (Object.getPrototypeOf(thisArg) === tget) {
                                        err.stack = err.stack.replace(
                                            'at Object.toString (',
                                            'at Function.toString (',
                                        );
                                    }

                                    throw err;
                                }
                            },
                        });
                    }
                    useStrictModeExceptions(prop);
                    return Reflect.get(target, prop, receiver);
                },
            };

            const toStringProxy = new Proxy(
                Function.prototype.toString,
                stripProxyFromErrors(handler),
            );
            redefineProperty(Function.prototype, 'toString', {
                value: toStringProxy,
            });
        }

        function makeNativeString(name = '') {
            return cache.nativeToStringStr.replace('toString', name || '');
        }

        function redefineProperty(
            masterObject,
            propertyName,
            descriptorOverrides = {},
        ) {
            return Object.defineProperty(masterObject, propertyName, {
                // Copy over the existing descriptors (writable, enumerable, configurable, etc)
                ...(Object.getOwnPropertyDescriptor(masterObject, propertyName) || {}),
                // Add our overrides (e.g. value, get())
                ...descriptorOverrides,
            });
        }

        /**
         * For all the traps in the passed proxy handler, we wrap them in a try/catch and modify the error stack if they throw.
         * @param {*} handler A proxy handler object
         * @returns A new proxy handler object with error stack modifications
         */
        function stripProxyFromErrors(handler) {
            const newHandler = {};
            // We wrap each trap in the handler in a try/catch and modify the error stack if they throw
            const traps = Object.getOwnPropertyNames(handler);
            traps.forEach((trap) => {
                newHandler[trap] = function () {
                    try {
                        // Forward the call to the defined proxy handler
                        return handler[trap].apply(this, arguments || []); //eslint-disable-line
                    } catch (err) {
                        // Stack traces differ per browser, we only support chromium based ones currently
                        if (!err || !err.stack || !err.stack.includes(`at `)) {
                            throw err;
                        }

                        // When something throws within one of our traps the Proxy will show up in error stacks
                        // An earlier implementation of this code would simply strip lines with a blacklist,
                        // but it makes sense to be more surgical here and only remove lines related to our Proxy.
                        // We try to use a known "anchor" line for that and strip it with everything above it.
                        // If the anchor line cannot be found for some reason we fall back to our blacklist approach.

                        const stripWithBlacklist = (stack, stripFirstLine = true) => {
                            const blacklist = [
                                `at Reflect.${trap} `, // e.g. Reflect.get or Reflect.apply
                                `at Object.${trap} `, // e.g. Object.get or Object.apply
                                `at Object.newHandler.<computed> [as ${trap}] `, // caused by this very wrapper :-)
                                `at newHandler.<computed> [as ${trap}] `, // also caused by this wrapper :p
                            ];
                            return (
                                err.stack
                                    .split('\n')
                                    // Always remove the first (file) line in the stack (guaranteed to be our proxy)
                                    .filter(
                                        (line, index) =>
                                            !(index === 1 && stripFirstLine),
                                    )
                                    // Check if the line starts with one of our blacklisted strings
                                    .filter(
                                        (line) =>
                                            !blacklist.some((bl) =>
                                                line.trim().startsWith(bl),
                                            ),
                                    )
                                    .join('\n')
                            );
                        };

                        const stripWithAnchor = (stack, anchor) => {
                            const stackArr = stack.split('\n');
                            // eslint-disable-next-line no-param-reassign
                            anchor =
                                anchor ||
                                `at Object.newHandler.<computed> [as ${trap}] `; // Known first Proxy line in chromium
                            const anchorIndex = stackArr.findIndex((line) =>
                                line.trim().startsWith(anchor),
                            );
                            if (anchorIndex === -1) {
                                return false; // 404, anchor not found
                            }
                            // Strip everything from the top until we reach the anchor line
                            // Note: We're keeping the 1st line (zero index) as it's unrelated (e.g. `TypeError`)
                            stackArr.splice(1, anchorIndex);
                            return stackArr.join('\n');
                        };

                        const oldStackLines = err.stack.split('\n');
                        Error.captureStackTrace(err);
                        const newStackLines = err.stack.split('\n');

                        err.stack = [
                            newStackLines[0],
                            oldStackLines[1],
                            ...newStackLines.slice(1),
                        ].join('\n');

                        if ((err.stack || '').includes('toString (')) {
                            err.stack = stripWithBlacklist(err.stack, false);
                            throw err;
                        }

                        // Try using the anchor method, fallback to blacklist if necessary
                        err.stack =
                            stripWithAnchor(err.stack) || stripWithBlacklist(err.stack);

                        throw err; // Re-throw our now sanitized error
                    }
                };
            });
            return newHandler;
        }

        function overrideWebGl(webGl) {
            // try to override WebGl
            try {
                const getParameterProxyHandler = {
                    apply(target, ctx, args) {
                        const param = (args || [])[0];
                        const result = cache.Reflect.apply(target, ctx, args);
                        const debugInfo = ctx.getExtension('WEBGL_debug_renderer_info');
                        const UNMASKED_VENDOR_WEBGL =
                            (debugInfo && debugInfo.UNMASKED_VENDOR_WEBGL) || 37445;
                        const UNMASKED_RENDERER_WEBGL =
                            (debugInfo && debugInfo.UNMASKED_RENDERER_WEBGL) || 37446;

                        if (param === UNMASKED_VENDOR_WEBGL) {
                            return webGl.vendor;
                        }
                        if (param === UNMASKED_RENDERER_WEBGL) {
                            return webGl.renderer;
                        }

                        return result;
                    },
                    get(target, prop, receiver) {
                        useStrictModeExceptions(prop);
                        return Reflect.get(target, prop, receiver);
                    },
                };
                const addProxy = (obj, propName) => {
                    overridePropertyWithProxy(obj, propName, getParameterProxyHandler);
                };
                // For whatever weird reason loops don't play nice with Object.defineProperty, here's the next best thing:
                addProxy(WebGLRenderingContext.prototype, 'getParameter');
                addProxy(WebGL2RenderingContext.prototype, 'getParameter');
            } catch (err) {
                console.warn(err);
            }
        }

        const overrideCodecs = (audioCodecs, videoCodecs) => {
            try {
                const codecs = {
                    ...Object.fromEntries(
                        Object.entries(audioCodecs).map(([key, value]) => [
                            `audio/${key}`,
                            value,
                        ]),
                    ),
                    ...Object.fromEntries(
                        Object.entries(videoCodecs).map(([key, value]) => [
                            `video/${key}`,
                            value,
                        ]),
                    ),
                };

                const findCodec = (codecString) => {
                    const [mime, codecSpec] = codecString.split(';');
                    if (mime === 'video/mp4') {
                        if (codecSpec && codecSpec.includes('avc1.42E01E')) {
                            // codec is missing from Chromium
                            return { name: mime, state: 'probably' };
                        }
                    }

                    const codec = Object.entries(codecs).find(
                        ([key]) => key === codecString.split(';')[0],
                    );
                    if (codec) {
                        return { name: codec[0], state: codec[1] };
                    }

                    return undefined;
                };

                const canPlayType = {
                    // eslint-disable-next-line
                    apply: function (target, ctx, args) {
                        if (!args || !args.length) {
                            return target.apply(ctx, args);
                        }
                        const [codecString] = args;
                        const codec = findCodec(codecString);

                        if (codec) {
                            return codec.state;
                        }

                        // If the codec is not in our collected data use
                        return target.apply(ctx, args);
                    },
                };

                overridePropertyWithProxy(
                    HTMLMediaElement.prototype,
                    'canPlayType',
                    canPlayType,
                );
            } catch (e) {
                console.warn(e);
            }
        };

        function overrideBattery(batteryInfo) {
            try {
                const getBattery = {
                    ...prototypeProxyHandler,
                    // eslint-disable-next-line
                    apply: async function () {
                        return batteryInfo;
                    },
                };

                if (navigator.getBattery) {
                    // Firefox does not have this method - to be fixed
                    overridePropertyWithProxy(
                        Object.getPrototypeOf(navigator),
                        'getBattery',
                        getBattery,
                    );
                }
            } catch (e) {
                console.warn(e);
            }
        }

        function overrideIntlAPI(language) {
            try {
                const innerHandler = {
                    construct(Target, [locales, options]) {
                        return new Target(locales ?? language, options);
                    },
                    apply(target, _, [locales, options]) {
                        return target(locales ?? language, options);
                    },
                };

                overridePropertyWithProxy(window, 'Intl', {
                    get(target, key) {
                        if (typeof key !== 'string' || key[0].toLowerCase() === key[0])
                            return target[key];
                        return new Proxy(target[key], innerHandler);
                    },
                });
            } catch (e) {
                console.warn(e);
            }
        }

        function makeHandler() {
            return {
                // Used by simple `navigator` getter evasions
                getterValue: (value) => ({
                    apply(target, ctx, args) {
                        // Let's fetch the value first, to trigger and escalate potential errors
                        // Illegal invocations like `navigator.__proto__.vendor` will throw here
                        const ret = cache.Reflect.apply(...arguments); // eslint-disable-line
                        if (args && args.length === 0) {
                            return value;
                        }
                        return ret;
                    },
                    get(target, prop, receiver) {
                        useStrictModeExceptions(prop);
                        return Reflect.get(target, prop, receiver);
                    },
                }),
            };
        }
        function overrideScreenByReassigning(target, newProperties) {
            for (const [prop, value] of Object.entries(newProperties)) {
                if (value > 0) {
                    // The 0 values are introduced by collecting in the hidden iframe.
                    // They are document sizes anyway so no need to test them or inject them.
                    // eslint-disable-next-line no-param-reassign
                    target[prop] = value;
                }
            }
        }

        function overrideWindowDimensionsProps(props) {
            try {
                overrideScreenByReassigning(window, props);
            } catch (e) {
                console.warn(e);
            }
        }

        function overrideDocumentDimensionsProps(props) {
            try {
                // FIX THIS = non-zero values here block the injecting process?
                // overrideScreenByReassigning(window.document.body, props);
            } catch (e) {
                console.warn(e);
            }
        }

        function replace(target, key, value) {
            if (target?.[key]) {
                // eslint-disable-next-line no-param-reassign
                target[key] = value;
            }
        }

        // Replaces all the WebRTC related methods with a recursive ES6 Proxy
        // This way, we don't have to model a mock WebRTC API and we still don't get any exceptions.
        function blockWebRTC() {
            const handler = {
                get: () => {
                    return new Proxy(() => {}, handler);
                },
                apply: () => {
                    return new Proxy(() => {}, handler);
                },
                construct: () => {
                    return new Proxy(() => {}, handler);
                },
            };

            const ConstrProxy = new Proxy(Object, handler);
            const proxy = new Proxy(() => {}, handler);

            replace(navigator.mediaDevices, 'getUserMedia', proxy);
            replace(navigator, 'webkitGetUserMedia', proxy);
            replace(navigator, 'mozGetUserMedia', proxy);
            replace(navigator, 'getUserMedia`', proxy);
            replace(window, 'webkitRTCPeerConnection', proxy);

            replace(window, 'RTCPeerConnection', ConstrProxy);
            replace(window, 'MediaStreamTrack', ConstrProxy);
        }

        function overrideUserAgentData(userAgentData) {
            try {
                const { brands, mobile, platform, ...highEntropyValues } =
                    userAgentData;
                // Override basic properties
                const getHighEntropyValues = {
                    // eslint-disable-next-line
                    apply: async function (target, ctx, args) {
                        // Just to throw original validation error
                        // Remove traces of our Proxy
                        const stripErrorStack = (stack) =>
                            stack
                                .split('\n')
                                .filter((line) => !line.includes('at Object.apply'))
                                .filter((line) => !line.includes('at Object.get'))
                                .join('\n');

                        try {
                            if (!args || !args.length) {
                                return target.apply(ctx, args);
                            }
                            const [hints] = args;
                            await target.apply(ctx, args);

                            const data = { brands, mobile, platform };
                            hints.forEach((hint) => {
                                data[hint] = highEntropyValues[hint];
                            });
                            return data;
                        } catch (err) {
                            err.stack = stripErrorStack(err.stack);
                            throw err;
                        }
                    },
                };

                if (window.navigator.userAgentData) {
                    // Firefox does not contain this property - to be fixed
                    overridePropertyWithProxy(
                        Object.getPrototypeOf(window.navigator.userAgentData),
                        'getHighEntropyValues',
                        getHighEntropyValues,
                    );

                    overrideInstancePrototype(window.navigator.userAgentData, {
                        brands,
                        mobile,
                        platform,
                    });
                }
            } catch (e) {
                console.warn(e);
            }
        }

        function fixWindowChrome() {
            if (isChrome && !window.chrome) {
                Object.defineProperty(window, 'chrome', {
                    writable: true,
                    enumerable: true,
                    configurable: false,
                    value: {}, // incomplete, todo!
                });
            }
        }

        // heavily inspired by https://github.com/berstend/puppeteer-extra/, check it out!
        function fixPermissions() {
            const isSecure = document.location.protocol.startsWith('https');

            if (isSecure) {
                overrideGetterWithProxy(Notification, 'permission', {
                    apply() {
                        return 'default';
                    },
                });
            }

            if (!isSecure) {
                const handler = {
                    apply(target, ctx, args) {
                        const param = (args || [])[0];

                        const isNotifications =
                            param && param.name && param.name === 'notifications';
                        if (!isNotifications) {
                            return cache.Reflect.apply(target, ctx, args);
                        }

                        return Promise.resolve(
                            Object.setPrototypeOf(
                                {
                                    state: 'denied',
                                    onchange: null,
                                },
                                PermissionStatus.prototype,
                            ),
                        );
                    },
                };

                overridePropertyWithProxy(Permissions.prototype, 'query', handler);
            }
        }

        function fixIframeContentWindow() {
            try {
                // Adds a contentWindow proxy to the provided iframe element
                const addContentWindowProxy = (iframe) => {
                    const contentWindowProxy = {
                        get(target, key) {
                            if (key === 'self') {
                                return this;
                            }
                            if (key === 'frameElement') {
                                return iframe;
                            }

                            if (key === '0') {
                                return undefined;
                            }
                            return Reflect.get(target, key);
                        },
                    };

                    if (!iframe.contentWindow) {
                        const proxy = new Proxy(window, contentWindowProxy);
                        Object.defineProperty(iframe, 'contentWindow', {
                            get() {
                                return proxy;
                            },
                            set(newValue) {},
                            enumerable: true,
                            configurable: false,
                        });
                    }
                };

                // Handles iframe element creation, augments `srcdoc` property so we can intercept further
                const handleIframeCreation = (target, thisArg, args) => {
                    const iframe = target.apply(thisArg, args);

                    // We need to keep the originals around
                    const _iframe = iframe;
                    const _srcdoc = _iframe.srcdoc;

                    // Add hook for the srcdoc property
                    // We need to be very surgical here to not break other iframes by accident
                    Object.defineProperty(iframe, 'srcdoc', {
                        configurable: true, // Important, so we can reset this later
                        get() {
                            return _srcdoc;
                        },
                        set(newValue) {
                            addContentWindowProxy(this);
                            const srcdoc = `${newValue}`;
                            // Reset property, the hook is only needed once
                            Object.defineProperty(iframe, 'srcdoc', {
                                configurable: false,
                                writable: false,
                                value: srcdoc,
                            });
                            _iframe.setAttribute('srcdoc', srcdoc);
                        },
                    });
                    return iframe;
                };

                // Adds a hook to intercept iframe creation events
                const addIframeCreationSniffer = () => {
                    const createElementHandler = {
                        // Make toString() native
                        get(target, key) {
                            return Reflect.get(target, key);
                        },
                        apply(target, thisArg, args) {
                            if (`${args[0]}`.toLowerCase() === 'iframe') {
                                // Everything as usual
                                return handleIframeCreation(target, thisArg, args);
                            }
                            return target.apply(thisArg, args);
                        },
                    };

                    // All this just due to iframes with srcdoc bug
                    overridePropertyWithProxy(
                        document,
                        'createElement',
                        createElementHandler,
                    );
                };

                // Let's go
                addIframeCreationSniffer();
            } catch (err) {
                // warning message supressed (see https://github.com/apify/fingerprint-suite/issues/61).
                // console.warn(err)
            }
        }

        function fixPluginArray() {
            if (window.navigator.plugins.length !== 0) {
                return;
            }

            Object.defineProperty(navigator, 'plugins', {
                get: () => {
                    const ChromiumPDFPlugin = Object.create(Plugin.prototype, {
                        description: {
                            value: 'Portable Document Format',
                            enumerable: false,
                        },
                        filename: { value: 'internal-pdf-viewer', enumerable: false },
                        name: { value: 'Chromium PDF Plugin', enumerable: false },
                    });

                    return Object.create(PluginArray.prototype, {
                        length: { value: 1 },
                        0: { value: ChromiumPDFPlugin },
                    });
                },
            });
        }

        function runHeadlessFixes() {
            try {
                if (isHeadlessChromium) {
                    fixWindowChrome();
                    fixPermissions();
                    fixIframeContentWindow();
                    fixPluginArray();
                }
            } catch (e) {
                console.error(e);
            }
        }

        function overrideStatic() {
            try {
                window.SharedArrayBuffer = undefined;
            } catch (e) {
                console.error(e);
            }
        }
        """#

    // MARK: - 表单提交快照（非指纹面：POST 原样重发的数据来源）

    /// Intl 语言对齐（Octo 引擎没覆盖的部分）：搬入开源项目 Apify fingerprint-suite
    /// 的 JS 注入层（utils.js 原文 + overrideIntlAPI），让 Intl 在页面没指定语言时
    /// 默认用环境语言，resolvedOptions().locale 与 navigator.language 一致，
    /// 不被检测站标红。显式传语言的调用不受影响。
    /// 语言层（独立 WKUserScript，先于引擎注入）：与引擎分开执行，
    /// 引擎脚本中途抛错也波及不到它。内容 = fingerprint-suite 的 Intl 代理
    /// + Date/Number/String 的 toLocale* 内建方法包裹（不经过 Intl 对象，
    /// 引擎锁住 Intl 时这层仍生效）+ defineProperty 版构造器回退。
    static func languageLayer(language: String, seed: Int) -> String {
        let safe = language
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        // Worker 作用域里没有 WKUserScript：把语言层源码（带 worker shim）
        // 作为字符串交给页面侧的 Worker 钩子，由它前置进每个经典 Worker。
        let seedLine = "const __HB_SEED = \(seed);\n"
        let plain = "const LOC = \"" + safe + "\";\n" + seedLine + suiteUtils + "\n" + languageDriver + "\n" + noiseLayer
        let workerSrc = "var window = (typeof window !== \"undefined\") ? window : self;\n" + plain + "\n" + workerDateFix + "\n"
        var workerLiteral = "\"\""
        if let data = try? JSONEncoder().encode(workerSrc),
           let encoded = String(data: data, encoding: .utf8) {
            workerLiteral = encoded
        }
        return ";(() => {\nconst LOC = \"" + safe + "\";\n" + seedLine + "const __HB_WORKER_SRC = " + workerLiteral + ";\n" + suiteUtils + "\n" + languageDriver + "\n" + noiseLayer + "\n" + workerHook + "\n})();"
    }

    /// 噪声层：种子驱动的 Canvas/音频确定性噪声（随语言层一起进页面
    /// 与 Worker）。种子 = 本次会话种子：开自动换指纹时每次打开都
    /// 不同，关掉时退回环境 ID 派生的固定种子。
    private static let noiseLayer = #"""
        // Seeded fingerprint noise — canvas + audio.
        // Runs inside languageLayer() after the Intl driver (page) and inside
        // the worker bootstrap after workerDateFix. __HB_SEED is in scope.
        // Deterministic per seed: same content -> same output within a
        // session; a different seed -> a different canvas/audio hash.
        // Wrappers are registered with the Intl driver's camouflage
        // registrar (Function.prototype.toString.__hbReg) so their
        // toString stays native-looking, and keep the original name.
        (() => {
          try {
            var SEED = (typeof __HB_SEED === "number" ? __HB_SEED : 0) >>> 0;
            if (!SEED) return;
            var reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            function camouflage(fn, name, len) {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
              else {
                try { fn.toString = function () { return "function " + name + "() { [native code] }"; }; } catch (e) {}
              }
            }
            function mulberry(seed) {
              var a = seed >>> 0;
              return function () {
                a = (a + 0x6D2B79F5) | 0;
                var t = Math.imul(a ^ (a >>> 15), 1 | a);
                t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
                return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
              };
            }
            // Flip the low bit of ~1.5% of pixels (one channel each). The
            // pattern depends only on (seed, width, height), so repeated
            // reads of the same canvas agree with each other.
            function perturbPixels(data, w, h) {
              var rand = mulberry((SEED ^ Math.imul(w, 2654435761) ^ Math.imul(h, 40503)) >>> 0);
              for (var i = 0; i < data.length; i += 4) {
                if (rand() < 0.0156) {
                  var c = (rand() * 3) | 0;
                  data[i + c] = data[i + c] ^ 1;
                }
              }
            }

            // ---- Canvas 2D readback ----
            // Originals are captured per context class before wrapping, so the
            // encoding path below can read the copy with the matching original
            // (perturbing exactly once, identically to the direct-read path).
            var origGID = { page: null, off: null };
            function wrapGetImageData(proto, slot) {
              if (!proto || typeof proto.getImageData !== "function") return;
              var orig = proto.getImageData;
              origGID[slot] = orig;
              var w = function () {
                var img = orig.apply(this, arguments);
                try { perturbPixels(img.data, img.width, img.height); } catch (e) {}
                return img;
              };
              camouflage(w, "getImageData", orig.length);
              proto.getImageData = w;
            }
            if (typeof CanvasRenderingContext2D !== "undefined") wrapGetImageData(CanvasRenderingContext2D.prototype, "page");
            if (typeof OffscreenCanvasRenderingContext2D !== "undefined") wrapGetImageData(OffscreenCanvasRenderingContext2D.prototype, "off");

            // ---- Canvas encoding (toDataURL / toBlob / convertToBlob) ----
            // Encode a perturbed copy so the visible canvas is never altered.
            function perturbedCopy(canvas) {
              var w = canvas.width, h = canvas.height;
              if (!w || !h) return null;
              try {
                var copy, ctx, gid;
                if (typeof HTMLCanvasElement !== "undefined" && canvas instanceof HTMLCanvasElement) {
                  copy = document.createElement("canvas");
                  gid = origGID.page;
                } else if (typeof OffscreenCanvas !== "undefined") {
                  copy = new OffscreenCanvas(w, h);
                  gid = origGID.off || origGID.page;
                } else return null;
                if (!gid) return null;
                copy.width = w; copy.height = h;
                ctx = copy.getContext("2d");
                if (!ctx) return null;
                ctx.drawImage(canvas, 0, 0);
                var img = gid.call(ctx, 0, 0, w, h);
                perturbPixels(img.data, w, h);
                ctx.putImageData(img, 0, 0);
                return copy;
              } catch (e) { return null; }
            }
            if (typeof HTMLCanvasElement !== "undefined") {
              var hp = HTMLCanvasElement.prototype;
              if (typeof hp.toDataURL === "function") {
                var origURL = hp.toDataURL;
                var wURL = function () {
                  var c = perturbedCopy(this);
                  return c ? origURL.apply(c, arguments) : origURL.apply(this, arguments);
                };
                camouflage(wURL, "toDataURL", origURL.length);
                hp.toDataURL = wURL;
              }
              if (typeof hp.toBlob === "function") {
                var origBlob = hp.toBlob;
                var wBlob = function () {
                  var c = perturbedCopy(this);
                  return c ? origBlob.apply(c, arguments) : origBlob.apply(this, arguments);
                };
                camouflage(wBlob, "toBlob", origBlob.length);
                hp.toBlob = wBlob;
              }
            }
            if (typeof OffscreenCanvas !== "undefined" && typeof OffscreenCanvas.prototype.convertToBlob === "function") {
              var op = OffscreenCanvas.prototype;
              var origConv = op.convertToBlob;
              var wConv = function () {
                var c = perturbedCopy(this);
                return c ? origConv.apply(c, arguments) : origConv.apply(this, arguments);
              };
              camouflage(wConv, "convertToBlob", origConv.length);
              op.convertToBlob = wConv;
            }

            // ---- Audio (OfflineAudioContext fingerprint reads) ----
            // Epsilon noise on getChannelData, once per (buffer, channel):
            // deterministic from the seed, far below audibility.
            if (typeof AudioBuffer !== "undefined" && typeof AudioBuffer.prototype.getChannelData === "function") {
              var aproto = AudioBuffer.prototype;
              var origChan = aproto.getChannelData;
              var doneChannels = (typeof WeakMap !== "undefined") ? new WeakMap() : null;
              var wChan = function (channel) {
                var data = origChan.apply(this, arguments);
                try {
                  if (doneChannels) {
                    var rec = doneChannels.get(this);
                    if (!rec) { rec = {}; doneChannels.set(this, rec); }
                    if (!rec[channel]) {
                      rec[channel] = true;
                      var rand = mulberry((SEED ^ Math.imul((channel | 0) + 1, 2246822519) ^ Math.imul(data.length, 3266489917)) >>> 0);
                      for (var i = 0; i < data.length; i++) {
                        data[i] = data[i] + (rand() - 0.5) * 0.000002;
                      }
                    }
                  }
                } catch (e) {}
                return data;
              };
              camouflage(wChan, "getChannelData", origChan.length);
              aproto.getChannelData = wChan;
            }
          } catch (e) {}
        })();
        """#

    private static let languageDriver = #"""
        // Intl driver v3 — runs inside languageLayer() right after suiteUtils.
        // LOC (target locale string) and overrideIntlAPI are in scope.
        // Layers: (1) suite proxy override of Intl constructors, (2) intrinsic
        // toLocale* wraps that never touch the Intl object, (3) self-check
        // constructor fallback if the default locale still is not LOC,
        // (4) a chaining Function.prototype.toString hook so every wrapped
        // function also survives Function.prototype.toString.call(fn) checks
        // and Intl constructors report their real names (not "ProxyObject").
        try { overrideIntlAPI(LOC); } catch (e) {}
        var __wrapped = []; // [fn, nativeName] pairs for the toString hook
        try {
          var __mkNative = function (fn, name) {
            try {
              fn.toString = function () { return "function " + name + "() { [native code] }"; };
            } catch (e) {}
            return fn;
          };
          var __wrapMethod = function (proto, name, locIdx) {
            try {
              if (!proto) return;
              var orig = proto[name];
              if (typeof orig !== "function") return;
              var w = function () {
                var a = Array.prototype.slice.call(arguments);
                if (a[locIdx] === undefined) a[locIdx] = LOC;
                return orig.apply(this, a);
              };
              try { Object.defineProperty(w, "name", { value: name }); } catch (e) {}
              __mkNative(w, name);
              proto[name] = w;
              __wrapped.push([w, name]);
            } catch (e) {}
          };
          __wrapMethod(Date.prototype, "toLocaleString", 0);
          __wrapMethod(Date.prototype, "toLocaleDateString", 0);
          __wrapMethod(Date.prototype, "toLocaleTimeString", 0);
          __wrapMethod(Number.prototype, "toLocaleString", 0);
          // JSC lazily materializes String.prototype.toLocaleCompare in some
          // builds; one warm-up call makes the property readable before wrapping.
          try { "".localeCompare(""); } catch (e) {}
          __wrapMethod(String.prototype, "toLocaleCompare", 1);
          try {
            if (typeof BigInt === "function" && BigInt.prototype) {
              __wrapMethod(BigInt.prototype, "toLocaleString", 0);
            }
          } catch (e) {}
          try {
            // Temporal (present in newer JSC): its toLocaleString takes locales first.
            var T = (typeof Temporal !== "undefined") ? Temporal : undefined;
            if (T) {
              ["Instant", "PlainDate", "PlainDateTime", "PlainTime", "PlainMonthDay", "PlainYearMonth", "ZonedDateTime"].forEach(function (k) {
                try { if (T[k] && T[k].prototype) __wrapMethod(T[k].prototype, "toLocaleString", 0); } catch (e) {}
              });
            }
          } catch (e) {}
        } catch (e) {}
        try {
          var __loc = "";
          try { __loc = new Intl.DateTimeFormat().resolvedOptions().locale || ""; } catch (e) {}
          if (__loc.indexOf(LOC.slice(0, 2)) !== 0) {
            var names = ["DateTimeFormat", "NumberFormat", "Collator", "PluralRules", "RelativeTimeFormat", "ListFormat", "DisplayNames", "Segmenter", "DurationFormat"];
            for (var i = 0; i < names.length; i++) {
              var k = names[i];
              var C = Intl[k];
              if (typeof C !== "function") continue;
              var W = (function (Ctor, key) {
                var f = function (locales, opts) { return new Ctor(locales === undefined ? LOC : locales, opts); };
                Object.setPrototypeOf(f, Ctor);
                f.prototype = Ctor.prototype;
                try {
                  Object.defineProperty(f, "name", { value: key });
                  f.toString = function () { return "function " + key + "() { [native code] }"; };
                } catch (e) {}
                return f;
              })(C, k);
              var done = false;
              try { Object.defineProperty(Intl, k, { value: W, writable: true, configurable: true }); done = true; } catch (e) {}
              if (!done) { try { Intl[k] = W; } catch (e) {} }
            }
          }
        } catch (e) {}
        try {
          // (4) toString hook: registered functions answer with their native
          // string; everything else delegates to the previous toString (the
          // suite's proxy), so its own camouflage keeps working.
          var __nativeStrings = new WeakMap();
          var __reg = function (fn, str) { try { if (typeof fn === "function") __nativeStrings.set(fn, str); } catch (e) {} };
          for (var j = 0; j < __wrapped.length; j++) {
            __reg(__wrapped[j][0], "function " + __wrapped[j][1] + "() { [native code] }");
          }
          var __ctorNames = ["DateTimeFormat", "NumberFormat", "Collator", "PluralRules", "RelativeTimeFormat", "ListFormat", "DisplayNames", "Segmenter", "DurationFormat", "Locale", "getCanonicalLocales", "supportedLocalesOf"];
          for (var m = 0; m < __ctorNames.length; m++) {
            var cn = __ctorNames[m];
            try {
              if (typeof Intl[cn] === "function") {
                __reg(Intl[cn], "function " + cn + "() { [native code] }");
                // Direct fn.toString() calls bypass Function.prototype.toString;
                // try to pin a correct own toString on the constructor as well.
                try {
                  var ts = (function (s) { return function () { return s; }; })("function " + cn + "() { [native code] }");
                  __reg(ts, "function toString() { [native code] }");
                  Intl[cn].toString = ts;
                } catch (e) {}
              }
            } catch (e) {}
          }
          var __prevToString = Function.prototype.toString;
          var __intlCtorSet = { DateTimeFormat: 1, NumberFormat: 1, Collator: 1, PluralRules: 1, RelativeTimeFormat: 1, ListFormat: 1, DisplayNames: 1, Segmenter: 1, DurationFormat: 1, Locale: 1 };
          var __toStringHook = function () {
            try { if (__nativeStrings.has(this)) return __nativeStrings.get(this); } catch (e) {}
            try {
              // The suite hands out a FRESH proxy per Intl.DateTimeFormat access,
              // so identity-keyed maps can never hit for constructors. Anchor on
              // the (stable) prototype object instead: only the genuine
              // constructor and its proxies share it.
              if (typeof this === "function" && this.name && __intlCtorSet[this.name]
                  && this.prototype && typeof Intl[this.name] === "function"
                  && this.prototype === Intl[this.name].prototype) {
                return "function " + this.name + "() { [native code] }";
              }
            } catch (e) {}
            return __prevToString.apply(this, arguments);
          };
          __reg(__toStringHook, "function toString() { [native code] }");
          try { __toStringHook.toString = function () { return "function toString() { [native code] }"; }; } catch (e) {}
          try { Object.defineProperty(__toStringHook, "name", { value: "toString" }); } catch (e) {}
          var __installed = false;
          try {
            Object.defineProperty(Function.prototype, "toString", { value: __toStringHook, writable: true, configurable: true });
            __installed = true;
          } catch (e) {}
          if (!__installed) { try { Function.prototype.toString = __toStringHook; } catch (e) {} }
          // Let later layers in the same script (the Worker coverage hook)
          // register their own wrappers with the same camouflage.
          try { Object.defineProperty(__toStringHook, "__hbReg", { value: __reg, configurable: true }); } catch (e) {}
        } catch (e) {}
        """#

    /// 表单捕获段：过去拼在指纹脚本尾部，现独立为单独的 WKUserScript
    /// （注入拼装要与 Octo 逐字一致：配置 + 引擎一个脚本，其余各自独立）。
    static var formCaptureSource: String { formCapture }

    private static let formCapture = #"""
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
          HTMLFormElement.prototype.submit = function () {
            postSnapshot(this, null);
            return origSubmit.call(this);
          };
          const origRS = HTMLFormElement.prototype.requestSubmit;
          if (origRS) {
            HTMLFormElement.prototype.requestSubmit = function (submitter) {
              postSnapshot(this, submitter || null);
              return origRS.call(this, submitter);
            };
          }
        } catch (e) {}
        """#

    private static let workerHook = #"""
        // Worker coverage — appended to the language layer, runs in page scope
        // after the Intl driver. WKUserScript never executes inside a Worker,
        // so this hook prepends the language layer (__HB_WORKER_SRC, in scope)
        // to every classic worker the page creates: blob workers are combined
        // into a new Blob ([layer, originalBlob]); URL workers get a bootstrap
        // that runs the layer and then importScripts the original script.
        try {
          if (typeof Worker === "function" && typeof __HB_WORKER_SRC === "string" && __HB_WORKER_SRC) {
            var __OrigWorker = Worker;
            var __blobRegistry = new Map();
            var __origCOU = URL.createObjectURL.bind(URL);
            var __hbCOU = null;
            try {
              __hbCOU = function (obj) {
                var u = __origCOU(obj);
                try { if (obj instanceof Blob) __blobRegistry.set(u, obj); } catch (e) {}
                return u;
              };
              try { __hbCOU.toString = function () { return "function createObjectURL() { [native code] }"; }; } catch (e) {}
              URL.createObjectURL = __hbCOU;
            } catch (e) {}
            var __HBWorker = function (url, opts) {
              try {
                if (opts && opts.type === "module") return new __OrigWorker(url, opts);
                if (typeof url === "string" && __blobRegistry.has(url)) {
                  var combined = new Blob([__HB_WORKER_SRC + "\n", __blobRegistry.get(url)], { type: "text/javascript" });
                  return new __OrigWorker(__origCOU(combined), opts);
                }
                var abs = new URL(String(url), location.href).href;
                var boot = __HB_WORKER_SRC + "\ntry{importScripts(" + JSON.stringify(abs) + ");}catch(e){}";
                return new __OrigWorker(__origCOU(new Blob([boot], { type: "text/javascript" })), opts);
              } catch (e) { return new __OrigWorker(url, opts); }
            };
            try { __HBWorker.prototype = __OrigWorker.prototype; } catch (e) {}
            try { Object.defineProperty(__HBWorker, "name", { value: "Worker" }); } catch (e) {}
            try { Object.defineProperty(__HBWorker, "length", { value: 1 }); } catch (e) {}
            try { __HBWorker.toString = function () { return "function Worker() { [native code] }"; }; } catch (e) {}
            try {
              var __regFn = Function.prototype.toString.__hbReg;
              if (typeof __regFn === "function") {
                __regFn(__HBWorker, "function Worker() { [native code] }");
                if (__hbCOU) __regFn(__hbCOU, "function createObjectURL() { [native code] }");
              }
            } catch (e) {}
            var __wInstalled = false;
            try {
              Object.defineProperty(window, "Worker", { value: __HBWorker, writable: true, configurable: true });
              __wInstalled = true;
            } catch (e) {}
            if (!__wInstalled) { try { window.Worker = __HBWorker; } catch (e) {} }
          }
        } catch (e) {}
        """#

    private static let workerDateFix = #"""
        // Worker Date-string fix — appended by the Worker hook AFTER the
        // original worker script, so it ends up outermost in the worker.
        // In workers, Intl formatting and the Date getters follow the profile
        // timezone, but Date's string conversions (toString / toLocaleString /
        // toDateString / toTimeString / toLocaleDateString / toLocaleTimeString)
        // still render the system timezone. Re-render them from Intl parts
        // pinned to the profile timezone (the one resolvedOptions reports).
        try {
          var __hbLoc = (typeof LOC !== "undefined") ? LOC : undefined;
          var __hbProfTZ = function () {
            try { return new Intl.DateTimeFormat().resolvedOptions().timeZone || null; } catch (e) { return null; }
          };
          var __hbParts = function (d, tz, loc, withTime) {
            var o = { timeZone: tz, weekday: "short", month: "short", day: "2-digit", year: "numeric" };
            if (withTime) { o.hour = "2-digit"; o.minute = "2-digit"; o.second = "2-digit"; o.hourCycle = "h23"; }
            var ps = new Intl.DateTimeFormat(loc || "en-US", o).formatToParts(d);
            var m = {};
            for (var i = 0; i < ps.length; i++) m[ps[i].type] = ps[i].value;
            if (m.hour === "24") m.hour = "00";
            return m;
          };
          var __hbOffsetMin = function (d, tz) {
            var ps = new Intl.DateTimeFormat("en-US", { timeZone: tz, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23" }).formatToParts(d);
            var m = {};
            for (var i = 0; i < ps.length; i++) m[ps[i].type] = ps[i].value;
            var asUTC = Date.UTC(+m.year, +m.month - 1, +m.day, (+m.hour) % 24, +m.minute, +m.second);
            return Math.round((asUTC - Math.floor(d.getTime() / 1000) * 1000) / 60000);
          };
          var __hbGMT = function (off) {
            var s = off < 0 ? "-" : "+";
            var a = Math.abs(off);
            var h = String(Math.floor(a / 60)); if (h.length < 2) h = "0" + h;
            var mi = String(a % 60); if (mi.length < 2) mi = "0" + mi;
            return "GMT" + s + h + mi;
          };
          var __hbZoneName = function (d, tz) {
            try {
              var ps = new Intl.DateTimeFormat(__hbLoc, { timeZone: tz, timeZoneName: "long" }).formatToParts(d);
              for (var i = 0; i < ps.length; i++) if (ps[i].type === "timeZoneName") return ps[i].value;
            } catch (e) {}
            return "";
          };
          var __hbCamo = function (fn, name) {
            try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
            try { Object.defineProperty(fn, "length", { value: 0 }); } catch (e) {}
            try { fn.toString = function () { return "function " + name + "() { [native code] }"; }; } catch (e) {}
            try {
              if (typeof __reg === "function") __reg(fn, "function " + name + "() { [native code] }");
            } catch (e) {}
          };
          var __hbLock = function (name, fn) {
            try { Object.defineProperty(Date.prototype, name, { value: fn, writable: false, configurable: false, enumerable: false }); }
            catch (e) { try { Date.prototype[name] = fn; } catch (e2) {} }
          };
          var __hbFill = function (o, date, time) {
            o = o || {};
            var has = function (k) { return o[k] !== undefined; };
            var anyDate = has("weekday") || has("era") || has("year") || has("month") || has("day");
            var anyTime = has("hour") || has("minute") || has("second") || has("fractionalSecondDigits");
            var out = {};
            for (var k in o) out[k] = o[k];
            if (date && !anyDate) { out.year = "numeric"; out.month = "numeric"; out.day = "numeric"; }
            if (time && !anyTime) { out.hour = "numeric"; out.minute = "numeric"; out.second = "numeric"; }
            return out;
          };
          var __hbMakeLocale = function (orig, date, time) {
            return function (locales, options) {
              try {
                if (options && options.timeZone !== undefined) return orig.apply(this, arguments);
                var tz = __hbProfTZ();
                if (!tz) return orig.apply(this, arguments);
                var o = __hbFill(options ? Object.assign({}, options) : {}, date, time);
                o.timeZone = tz;
                return new Intl.DateTimeFormat(locales === undefined ? __hbLoc : locales, o).format(this);
              } catch (e) { return orig.apply(this, arguments); }
            };
          };
          var __origTLS = Date.prototype.toLocaleString;
          var __origTLDS = Date.prototype.toLocaleDateString;
          var __origTLTS = Date.prototype.toLocaleTimeString;
          var __wTLS = __hbMakeLocale(__origTLS, true, true);
          var __wTLDS = __hbMakeLocale(__origTLDS, true, false);
          var __wTLTS = __hbMakeLocale(__origTLTS, false, true);
          __hbCamo(__wTLS, "toLocaleString");
          __hbCamo(__wTLDS, "toLocaleDateString");
          __hbCamo(__wTLTS, "toLocaleTimeString");
          __hbLock("toLocaleString", __wTLS);
          __hbLock("toLocaleDateString", __wTLDS);
          __hbLock("toLocaleTimeString", __wTLTS);
          var __hbDateStr = function (d, tz) {
            var m = __hbParts(d, tz, "en-US", false);
            return m.weekday + " " + m.month + " " + m.day + " " + m.year;
          };
          var __hbTimeStr = function (d, tz) {
            var m = __hbParts(d, tz, "en-US", true);
            return m.hour + ":" + m.minute + ":" + m.second + " " + __hbGMT(__hbOffsetMin(d, tz)) + " (" + __hbZoneName(d, tz) + ")";
          };
          var __origToString = Date.prototype.toString;
          var __wToString = function () {
            try {
              if (isNaN(this.getTime())) return "Invalid Date";
              var tz = __hbProfTZ();
              if (!tz) return __origToString.call(this);
              return __hbDateStr(this, tz) + " " + __hbTimeStr(this, tz);
            } catch (e) { return __origToString.call(this); }
          };
          __hbCamo(__wToString, "toString");
          __hbLock("toString", __wToString);
          var __origTDS = Date.prototype.toDateString;
          var __wTDS = function () {
            try {
              if (isNaN(this.getTime())) return "Invalid Date";
              var tz = __hbProfTZ();
              if (!tz) return __origTDS.call(this);
              return __hbDateStr(this, tz);
            } catch (e) { return __origTDS.call(this); }
          };
          __hbCamo(__wTDS, "toDateString");
          __hbLock("toDateString", __wTDS);
          var __origTTS = Date.prototype.toTimeString;
          var __wTTS = function () {
            try {
              if (isNaN(this.getTime())) return "Invalid Date";
              var tz = __hbProfTZ();
              if (!tz) return __origTTS.call(this);
              return __hbTimeStr(this, tz);
            } catch (e) { return __origTTS.call(this); }
          };
          __hbCamo(__wTTS, "toTimeString");
          __hbLock("toTimeString", __wTTS);
        } catch (e) {}
        """#
}

