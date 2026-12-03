import Foundation

/// 指纹栈（2026-12-03 起全面换 AdsPower 的做法，AdsPower 引擎已移除——
/// Mitchell 定版：所有东西除了登录/订阅全搬 AdsPower，Octo 的不要）。
///
/// 组成（全部在语言层一次注入，文档开始、所有 frame）：
/// Apify fingerprint-suite 工具库 + Intl 驱动（语言/时区默认）+
/// 核心值层（navigator/screen)+ fetch/XHR 语言头层 + 种子噪声层
/// (canvas/audio/analyser)+ 页面 Date 时区重写 + ClientRects +
/// WebGL + 语音轮转 + WebRTC(AdsPower disabled 式 / altered 改写）+
/// 媒体设备别名 + 地理定位 + Worker 钩子（同一套组合进 Worker)。
/// UA 由原生侧 customUserAgent 设置，与两家一致。
/// 表单提交快照（POST 原样重发用）不是指纹面，单独一段脚本：
/// 字段经 WKScriptMessageHandler 直送原生侧存储，页面里不留全局变量。
enum FingerprintScript {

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

    /// Intl 语言对齐（AdsPower 引擎没覆盖的部分）：搬入开源项目 Apify fingerprint-suite
    /// 的 JS 注入层（utils.js 原文 + overrideIntlAPI），让 Intl 在页面没指定语言时
    /// 默认用环境语言，resolvedOptions().locale 与 navigator.language 一致，
    /// 不被检测站标红。显式传语言的调用不受影响。
    /// 语言层（独立 WKUserScript，先于引擎注入）：与引擎分开执行，
    /// 引擎脚本中途抛错也波及不到它。内容 = fingerprint-suite 的 Intl 代理
    /// + Date/Number/String 的 toLocale* 内建方法包裹（不经过 Intl 对象，
    /// 引擎锁住 Intl 时这层仍生效）+ defineProperty 版构造器回退。
    static func languageLayer(language: String, seed: Int, acceptLanguage: String, timezone: String, webglVendor: String, webglRenderer: String, platform: String, hardwareConcurrency: Int, deviceMemory: Int, screenWidth: Int, screenHeight: Int, devicePixelRatio: Double, webrtcMode: String, webrtcIP: String, geoLatitude: Double?, geoLongitude: Double?, doNotTrack: Bool, cameraURL: String, canvasID: Int, audioID: Int, rectsID: Int, webglID: Int, speechEnabled: Bool, screenAuto: Bool, webGLSpoof: Bool, canvasNoise: Bool, audioNoise: Bool, mediaSpoof: Bool, geoOff: Bool) -> String {
        let safe = language
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        // Worker 作用域里没有 WKUserScript：把语言层源码（带 worker shim）
        // 作为字符串交给页面侧的 Worker 钩子，由它前置进每个经典 Worker。
        let seedLine = "const __HB_SEED = \(seed);\n"
        let esc = { (s: String) in
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
        }
        let alLine = "const __HB_ACCEPT_LANG = \"" + esc(acceptLanguage) + "\";\n"
        let tzLine = "const __HB_TZ = \"" + esc(timezone) + "\";\n"
        let vgLine = "const __HB_WEBGL_VENDOR = \"" + esc(webglVendor) + "\";\n"
        let vrLine = "const __HB_WEBGL_RENDERER = \"" + esc(webglRenderer) + "\";\n"
        let coreLines = "const __HB_PLATFORM = \"" + esc(platform) + "\";\n"
            + "const __HB_HW = \(hardwareConcurrency);\n"
            + "const __HB_MEM = \(deviceMemory);\n"
            + "const __HB_SCREEN_W = \(screenWidth);\n"
            + "const __HB_SCREEN_H = \(screenHeight);\n"
            + "const __HB_DPR = \(devicePixelRatio);\n"
            + "const __HB_WEBRTC_MODE = \"" + esc(webrtcMode) + "\";\n"
            + "const __HB_WEBRTC_IP = \"" + esc(webrtcIP) + "\";\n"
            + "const __HB_WEBRTC_LOCAL = \"192.168.1.\(2 + (abs(seed) % 250))\";\n"
            + "const __HB_DNT = \(doNotTrack);\n"
            + "const __HB_CANVAS_ID = \(canvasID);\n"
            + "const __HB_AUDIO_ID = \(audioID);\n"
            + "const __HB_RECTS_ID = \(rectsID);\n"
            + "const __HB_WEBGL_ID = \(webglID);\n"
            + "const __HB_SPEECH = \(speechEnabled);\n"
            + "const __HB_SCREEN_AUTO = \(screenAuto);\n"
            + "const __HB_WEBGL_SPOOF = \(webGLSpoof ? 1 : 0);\n"
            + "const __HB_CANVAS_NOISE = \(canvasNoise ? 1 : 0);\n"
            + "const __HB_AUDIO_NOISE = \(audioNoise ? 1 : 0);\n"
            + "const __HB_MEDIA_SPOOF = \(mediaSpoof ? 1 : 0);\n"
            + "const __HB_GEO_OFF = \(geoOff ? 1 : 0);\n"
            + "const __HB_CAMERA_URL = \"" + esc(cameraURL) + "\";\n"
            + (geoLatitude != nil && geoLongitude != nil
                ? "const __HB_GEO_LAT = \(geoLatitude!);\nconst __HB_GEO_LON = \(geoLongitude!);\n"
                : "const __HB_GEO_LAT = null;\nconst __HB_GEO_LON = null;\n")
        let plain = "const LOC = \"" + safe + "\";\n" + seedLine + alLine + tzLine + vgLine + vrLine + coreLines + suiteUtils + "\n" + languageDriver + "\n" + coreLayer + "\n" + fetchLangLayer + "\n" + noiseLayer
        let workerSrc = "var window = (typeof window !== \"undefined\") ? window : self;\n" + plain + "\n" + dateLayer + "\n"
        var workerLiteral = "\"\""
        if let data = try? JSONEncoder().encode(workerSrc),
           let encoded = String(data: data, encoding: .utf8) {
            workerLiteral = encoded
        }
        return ";(() => {\nconst LOC = \"" + safe + "\";\n" + seedLine + alLine + tzLine + vgLine + vrLine + coreLines + "const __HB_WORKER_SRC = " + workerLiteral + ";\n" + suiteUtils + "\n" + languageDriver + "\n" + coreLayer + "\n" + fetchLangLayer + "\n" + noiseLayer + "\n" + dateLayer + "\n" + rectsLayer + "\n" + webglLayer + "\n" + voicesLayer + "\n" + webrtcLayer + "\n" + mediaLayer + "\n" + cameraLayer + "\n" + geoLayer + "\n" + workerHook + "\n})();"
    }

    /// 噪声层：种子驱动的 Canvas/音频确定性噪声（随语言层一起进页面
    /// 与 Worker）。种子 = 本次会话种子：开自动换指纹时每次打开都
    /// 不同，关掉时退回环境 ID 派生的固定种子。
    /// 请求头第二层（AdsPower 式）：包装 fetch 与 XHR send，把页面
    /// 自己发的请求的 Accept-Language 改成环境值——App 层请求头
    /// 只够得到主文档，够不到页面请求。随语言层进页面与 Worker。
    private static let fetchLangLayer = #"""
        // Accept-Language forcing for page-issued requests (layer 2, the
        // AdsPower approach): the app-level request header only covers
        // navigations the app itself starts; fetch/XHR issued by the page
        // carry WebKit's default header, which no native API can set per
        // profile. Wrapping fetch and XMLHttpRequest.send rewrites it to
        // the profile value — WebKit does not enforce the forbidden-header
        // rule for Accept-Language in either API (verified in the local
        // WebKit harness against an echo server). Runs in the page and in
        // workers (via the language layer's worker bootstrap).
        // __HB_ACCEPT_LANG (full header value) is in scope.
        (() => {
          try {
            const AL = (typeof __HB_ACCEPT_LANG === "string") ? __HB_ACCEPT_LANG : "";
            if (!AL) return;
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const camouflage = (fn, name, len) => {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
              else {
                try { fn.toString = function () { return "function " + name + "() { [native code] }"; }; } catch (e) {}
              }
            };
            const scope = (typeof window !== "undefined") ? window : self;
            if (typeof scope.fetch === "function") {
              const nativeFetch = scope.fetch.bind(scope);
              const wFetch = function (input, init) {
                try {
                  const sourceHeaders = init && init.headers
                    ? init.headers
                    : (typeof Request === "function" && input instanceof Request ? input.headers : undefined);
                  const headers = new Headers(sourceHeaders || {});
                  headers.set("Accept-Language", AL);
                  return nativeFetch(input, Object.assign({}, init || {}, { headers }));
                } catch (e) {
                  return nativeFetch(input, init);
                }
              };
              camouflage(wFetch, "fetch", nativeFetch.length);
              scope.fetch = wFetch;
            }
            if (typeof XMLHttpRequest !== "undefined" && XMLHttpRequest.prototype
                && typeof XMLHttpRequest.prototype.send === "function") {
              const nativeSend = XMLHttpRequest.prototype.send;
              const wSend = function (body) {
                try { this.setRequestHeader("Accept-Language", AL); } catch (e) {}
                return nativeSend.call(this, body);
              };
              camouflage(wSend, "send", nativeSend.length);
              XMLHttpRequest.prototype.send = wSend;
            }
          } catch (e) {}
        })();
        """#

    /// 页面 Date 时区重写（AdsPower 式第三层）：Date 的字符串渲染、
    /// getTimezoneOffset 与本地 getter/setter 全部按环境时区的墙钟
    /// 计算，否则本机时区会从每个页面漏出。只进页面（Worker 另有
    /// 引擎补丁 + workerDateFix 覆盖）。
    private static let dateLayer = #"""
        // Page-level Date timezone rewrite (layer 3, the AdsPower approach):
        // the Intl layer can default Intl's timezone, but Date's own string
        // rendering, getTimezoneOffset and the local getters/setters follow
        // the SYSTEM timezone in WebKit and cannot be set per profile any
        // other way — without this layer the host timezone leaks into every
        // page. All wall-clock math is derived from Intl formatToParts
        // pinned to the profile timezone. (Workers are covered separately:
        // the engine patches their getters/offset and workerDateFix renders
        // their strings.) __HB_TZ is in scope.
        (() => {
          try {
            let TZ = (typeof __HB_TZ === "string") ? __HB_TZ : "";
            if (!TZ || typeof Intl === "undefined" || !Intl.DateTimeFormat) return;
            const DTF = Intl.DateTimeFormat;
            // Validate/normalize like AdsPower: native validation first,
            // legacy space-separated names retried with underscores.
            TZ = TZ.trim();
            try {
              TZ = new DTF("en-US", { timeZone: TZ }).resolvedOptions().timeZone;
            } catch (e) {
              try {
                TZ = new DTF("en-US", { timeZone: TZ.replace(/ +/g, "_") }).resolvedOptions().timeZone;
              } catch (e2) { return; }
            }
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const camouflage = (fn, name, len) => {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
              else {
                try { fn.toString = function () { return "function " + name + "() { [native code] }"; }; } catch (e) {}
              }
            };

            const NativeDate = Date;
            const nativeGetTimezoneOffset = NativeDate.prototype.getTimezoneOffset;
            const nativeToString = NativeDate.prototype.toString;
            const nativeToDateString = NativeDate.prototype.toDateString;
            const nativeToTimeString = NativeDate.prototype.toTimeString;
            const prevToLocaleString = NativeDate.prototype.toLocaleString;
            const prevToLocaleDateString = NativeDate.prototype.toLocaleDateString;
            const prevToLocaleTimeString = NativeDate.prototype.toLocaleTimeString;
            const nativeParse = NativeDate.parse;
            const nativeGetTime = NativeDate.prototype.getTime;
            const nativeSetTime = NativeDate.prototype.setTime;
            const FIELDS = ["FullYear", "Month", "Date", "Day", "Hours", "Minutes", "Seconds", "Milliseconds"];
            const nativeGetters = {};
            for (const f of FIELDS) nativeGetters[f] = NativeDate.prototype["get" + f];
            const monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

            const formatter = new DTF("en-US", {
              timeZone: TZ, hourCycle: "h23", weekday: "short",
              year: "numeric", month: "2-digit", day: "2-digit",
              hour: "2-digit", minute: "2-digit", second: "2-digit",
              timeZoneName: "longOffset"
            });
            const partsOf = (date) => {
              const map = {};
              for (const part of formatter.formatToParts(date)) {
                if (part.type !== "literal") map[part.type] = part.value;
              }
              return map;
            };
            const offsetMinutes = (date) => {
              const map = partsOf(date);
              const wall = new NativeDate(0);
              wall.setUTCFullYear(+map.year, +map.month - 1, +map.day);
              wall.setUTCHours(+map.hour, +map.minute, +map.second, 0);
              return (Math.floor(nativeGetTime.call(date) / 1000) * 1000 - wall.getTime()) / 60000;
            };
            const gmtToken = (date) => {
              const offset = Math.trunc(offsetMinutes(date));
              const sign = offset <= 0 ? "+" : "-";
              const abs = Math.abs(offset);
              return "GMT" + sign + String(Math.floor(abs / 60)).padStart(2, "0") + String(abs % 60).padStart(2, "0");
            };
            const longName = (date) => {
              const f = new DTF("en-US", { timeZone: TZ, timeZoneName: "long" });
              const name = f.formatToParts(date).find((p) => p.type === "timeZoneName");
              return (name && name.value) || TZ;
            };
            const missingTZ = (o) => !o || o.timeZone === undefined || o.timeZone === null || o.timeZone === "";
            const withTimeZone = (options) => {
              const original = options && typeof options === "object" ? options : {};
              return new Proxy({}, {
                get(_t, key) {
                  const v = Reflect.get(original, key, original);
                  if (key === "timeZone" && (v === undefined || v === null || v === "")) return TZ;
                  return v;
                }
              });
            };
            const localWallTime = (date) => {
              const t = nativeGetTime.call(date);
              return Number.isFinite(t) ? t - offsetMinutes(date) * 60000 : NaN;
            };
            // Wall clock -> epoch with Date's DST policy: earlier instant
            // for overlaps, advance across a missing spring hour.
            const epochFromWallTime = (wallTime) => {
              if (!Number.isFinite(wallTime) || Math.abs(wallTime) > 8640000000000000) return NaN;
              const offsets = new Set();
              for (const delta of [-172800000, 0, 172800000]) {
                const sample = new NativeDate(wallTime + delta);
                if (Number.isFinite(sample.getTime())) offsets.add(offsetMinutes(sample));
              }
              const candidates = [...offsets].map((o) => wallTime + o * 60000);
              const exact = candidates.filter((e) => localWallTime(new NativeDate(e)) === wallTime);
              if (exact.length) return Math.min(...exact);
              const later = candidates.filter((e) => localWallTime(new NativeDate(e)) > wallTime);
              return later.length ? Math.min(...later) : NaN;
            };
            const wallFromFields = (y, mo, d, h, mi, s, ms) => {
              const wall = new NativeDate(0);
              wall.setUTCFullYear(y, mo, d);
              wall.setUTCHours(h, mi, s, ms);
              return wall.getTime();
            };
            const parseInProfileTimezone = (input) => {
              const text = String(input);
              const parsed = nativeParse(text);
              if (!Number.isFinite(parsed)) return parsed;
              const trimmed = text.trim();
              // ISO date-only strings are UTC; explicit offsets stay absolute.
              if (/^[+-]?[0-9]{4,6}(-[0-9]{2}){0,2}$/.test(trimmed)
                  || /[T ][0-9:.,]+ *(Z|[+-][0-9]{2}(:?[0-9]{2})?)$/i.test(trimmed)
                  || /(?:GMT|UTC| EST| EDT| CST| CDT| MST| MDT| PST| PDT)/i.test(trimmed)) return parsed;
              const iso = trimmed.match(/^([+-]?[0-9]{4,6})-([0-9]{2})-([0-9]{2})[T ]([0-9]{2}):([0-9]{2})(?::([0-9]{2})(?:[.]([0-9]+))?)?$/);
              if (iso) {
                return epochFromWallTime(wallFromFields(+iso[1], +iso[2] - 1, +iso[3], +iso[4], +iso[5],
                  +(iso[6] || 0), +((iso[7] || "").slice(0, 3).padEnd(3, "0"))));
              }
              const date = new NativeDate(parsed);
              return epochFromWallTime(wallFromFields(
                ...["FullYear", "Month", "Date", "Hours", "Minutes", "Seconds", "Milliseconds"].map((f) => nativeGetters[f].call(date))
              ));
            };

            const P = NativeDate.prototype;
            const wGetTZOffset = function () {
              if (isNaN(this.getTime())) return nativeGetTimezoneOffset.call(this);
              return Math.trunc(offsetMinutes(this));
            };
            camouflage(wGetTZOffset, "getTimezoneOffset", 0); P.getTimezoneOffset = wGetTZOffset;
            const wToDateString = function () {
              if (isNaN(this.getTime())) return nativeToDateString.call(this);
              const map = partsOf(this);
              return map.weekday + " " + monthNames[Number(map.month) - 1] + " " + map.day + " " + map.year;
            };
            camouflage(wToDateString, "toDateString", 0); P.toDateString = wToDateString;
            const wToTimeString = function () {
              if (isNaN(this.getTime())) return nativeToTimeString.call(this);
              const map = partsOf(this);
              return map.hour + ":" + map.minute + ":" + map.second + " " + gmtToken(this) + " (" + longName(this) + ")";
            };
            camouflage(wToTimeString, "toTimeString", 0); P.toTimeString = wToTimeString;
            const wToString = function () {
              if (isNaN(this.getTime())) return nativeToString.call(this);
              return this.toDateString() + " " + this.toTimeString();
            };
            camouflage(wToString, "toString", 0); P.toString = wToString;
            const mkLocale = (prev, name) => {
              const w = function (locales, options) { return prev.call(this, locales, withTimeZone(options)); };
              camouflage(w, name, prev.length);
              return w;
            };
            P.toLocaleString = mkLocale(prevToLocaleString, "toLocaleString");
            P.toLocaleDateString = mkLocale(prevToLocaleDateString, "toLocaleDateString");
            P.toLocaleTimeString = mkLocale(prevToLocaleTimeString, "toLocaleTimeString");

            for (const f of FIELDS) {
              const w = function () {
                const wall = new NativeDate(localWallTime(this));
                return NativeDate.prototype["getUTC" + f].call(wall);
              };
              camouflage(w, "get" + f, 0);
              P["get" + f] = w;
            }
            const wGetYear = function () { return this.getFullYear() - 1900; };
            camouflage(wGetYear, "getYear", 0); P.getYear = wGetYear;
            for (const f of ["FullYear", "Month", "Date", "Hours", "Minutes", "Seconds", "Milliseconds"]) {
              const utcSetter = NativeDate.prototype["setUTC" + f];
              const w = function (...args) {
                let wallTime = localWallTime(this);
                if (f === "FullYear" && !Number.isFinite(wallTime)) wallTime = 0;
                const wall = new NativeDate(wallTime);
                utcSetter.apply(wall, args);
                return nativeSetTime.call(this, epochFromWallTime(wall.getTime()));
              };
              camouflage(w, "set" + f, utcSetter.length);
              P["set" + f] = w;
            }
            const wSetYear = function (year) {
              let v = +year;
              if (v >= 0 && v <= 99) v = Math.trunc(v) + 1900;
              return this.setFullYear(v);
            };
            camouflage(wSetYear, "setYear", 1); P.setYear = wSetYear;

            const toPrimitive = (value) => {
              if (Object(value) !== value) return value;
              const exotic = value[Symbol.toPrimitive];
              if (exotic != null) {
                const r = exotic.call(value, "default");
                if (Object(r) === r) throw new TypeError("Cannot convert object to primitive value");
                return r;
              }
              for (const key of ["valueOf", "toString"]) {
                if (typeof value[key] === "function") {
                  const r = value[key]();
                  if (Object(r) !== r) return r;
                }
              }
              throw new TypeError("Cannot convert object to primitive value");
            };
            const ProfileDate = new Proxy(NativeDate, {
              apply() { return new NativeDate().toString(); },
              construct(target, args, newTarget) {
                if (!args.length) return Reflect.construct(target, args, newTarget);
                let timestamp;
                if (args.length === 1) {
                  try { timestamp = nativeGetTime.call(args[0]); } catch (e) {
                    const v = toPrimitive(args[0]);
                    timestamp = typeof v === "string" ? parseInProfileTimezone(v) : +v;
                  }
                } else {
                  timestamp = epochFromWallTime(NativeDate.UTC(...args));
                }
                return Reflect.construct(target, [timestamp], newTarget);
              },
              get(target, key, receiver) {
                return key === "parse" ? parseInProfileTimezone : Reflect.get(target, key, receiver);
              }
            });
            try { Object.defineProperty(NativeDate.prototype, "constructor", { value: ProfileDate, configurable: true, writable: true }); } catch (e) {}
            window.Date = ProfileDate;
          } catch (e) {}
        })();
        """#

    /// ClientRects 微偏移（AdsPower 指纹模块）：几何读数按种子做亚像素平移。
    private static let rectsLayer = #"""
        // ClientRects micro-offset (AdsPower fingerprint module): geometry
        // reads get a deterministic sub-pixel shift keyed by the session
        // seed, so getBoundingClientRect/getClientRects hashes differ per
        // fingerprint while layouts stay visually identical (max 0.0001px).
        // __HB_RECTS_ID is in scope (0 = fall back to index-based shift).
        (() => {
          try {
            const RSEED = (typeof __HB_RECTS_ID === "number") ? __HB_RECTS_ID >>> 0 : 0;
            function mulberry(seed) {
              let a = seed >>> 0;
              return function () {
                a = (a + 0x6D2B79F5) | 0;
                let t = Math.imul(a ^ (a >>> 15), 1 | a);
                t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
                return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
              };
            }
            const SEED = (typeof __HB_SEED === "number" ? __HB_SEED : 0) >>> 0;
            if (!SEED) return;
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const camouflage = (fn, name, len) => {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
              else {
                try { fn.toString = function () { return "function " + name + "() { [native code] }"; }; } catch (e) {}
              }
            };
            const value = (index) => {
              let t = (SEED ^ Math.imul((index | 0) + 1, 2654435761)) >>> 0;
              t = Math.imul(t ^ (t >>> 15), 2246822519);
              t = (t ^ (t >>> 13)) >>> 0;
              return ((t % 2001) - 1000) / 1000;
            };
            const shiftRect = (rect, index) => {
              const delta = RSEED ? (mulberry((RSEED ^ Math.imul(index + 1, 2654435761)) >>> 0)() - 0.5) * 0.0002 : value(index) * 0.0001;
              return new DOMRect(rect.x + delta, rect.y + delta, rect.width, rect.height);
            };
            const patchRects = (proto) => {
              if (!proto) return;
              if (typeof proto.getBoundingClientRect === "function") {
                const native = proto.getBoundingClientRect;
                const w = function () { return shiftRect(native.apply(this, arguments), 1); };
                camouflage(w, "getBoundingClientRect", native.length);
                proto.getBoundingClientRect = w;
              }
              if (typeof proto.getClientRects === "function") {
                const native = proto.getClientRects;
                const w = function () {
                  const nativeRects = native.apply(this, arguments);
                  const shifted = Array.from(nativeRects, (rect, i) => shiftRect(rect, i + 2));
                  return new Proxy(nativeRects, {
                    get(target, key, receiver) {
                      if (key === "item") return (i) => shifted[i] || null;
                      if (key === Symbol.iterator) return shifted[Symbol.iterator].bind(shifted);
                      if (typeof key === "string" && /^\d+$/.test(key)) return shifted[Number(key)];
                      return Reflect.get(target, key, target);
                    }
                  });
                };
                camouflage(w, "getClientRects", native.length);
                proto.getClientRects = w;
              }
            };
            if (typeof Element !== "undefined") patchRects(Element.prototype);
            if (typeof Range !== "undefined") patchRects(Range.prototype);
          } catch (e) {}
        })();
        """#

    /// WebGL（AdsPower 指纹模块）：getParameter 返回环境的 vendor/renderer
    /// （模型字段此前无人消费），readPixels 加种子噪声。
    private static let webglLayer = #"""
        // WebGL vendor/renderer + readPixels noise (AdsPower fingerprint
        // module): getParameter returns the profile's configured
        // UNMASKED_VENDOR_WEBGL / UNMASKED_RENDERER_WEBGL (the profile
        // fields existed in Hinata but nothing consumed them until now),
        // and readPixels output gets the same seeded ±1 treatment as the
        // 2D canvas export path in the noise layer.
        // __HB_SEED, __HB_WEBGL_ID, __HB_WEBGL_SPOOF, __HB_WEBGL_VENDOR, __HB_WEBGL_RENDERER are in scope.
        (() => {
          try {
            const SEED = (typeof __HB_WEBGL_ID === "number" && __HB_WEBGL_ID ? __HB_WEBGL_ID : ((typeof __HB_SEED === "number" ? __HB_SEED : 0))) >>> 0;
            const SPOOF = (typeof __HB_WEBGL_SPOOF === "number" ? __HB_WEBGL_SPOOF : 1) !== 0;
            const VENDOR = (typeof __HB_WEBGL_VENDOR === "string") ? __HB_WEBGL_VENDOR : "";
            const RENDERER = (typeof __HB_WEBGL_RENDERER === "string") ? __HB_WEBGL_RENDERER : "";
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const camouflage = (fn, name, len) => {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
              else {
                try { fn.toString = function () { return "function " + name + "() { [native code] }"; }; } catch (e) {}
              }
            };
            const value = (index) => {
              let t = (SEED ^ Math.imul((index | 0) + 1, 2654435761) ^ 0x9e3779b9) >>> 0;
              t = Math.imul(t ^ (t >>> 15), 2246822519);
              t = (t ^ (t >>> 13)) >>> 0;
              return ((t % 2001) - 1000) / 1000;
            };
            const patchPrototype = (proto) => {
              if (!proto) return;
              if (SPOOF && (VENDOR || RENDERER) && typeof proto.getParameter === "function") {
                const native = proto.getParameter;
                const w = function (parameter) {
                  try {
                    const debugInfo = this.getExtension && this.getExtension("WEBGL_debug_renderer_info");
                    if (debugInfo) {
                      if (VENDOR && parameter === debugInfo.UNMASKED_VENDOR_WEBGL) return VENDOR;
                      if (RENDERER && parameter === debugInfo.UNMASKED_RENDERER_WEBGL) return RENDERER;
                    }
                  } catch (e) {}
                  return native.apply(this, arguments);
                };
                camouflage(w, "getParameter", native.length);
                proto.getParameter = w;
              }
              if (SEED && typeof proto.readPixels === "function") {
                const native = proto.readPixels;
                const w = function () {
                  const result = native.apply(this, arguments);
                  try {
                    const pixels = arguments.length >= 7 ? arguments[6] : null;
                    if (pixels && pixels.length) {
                      const step = pixels.length > 4096 ? 16 : 4;
                      for (let i = 0; i + 3 < pixels.length; i += step) {
                        const delta = value(i / 4) >= 0 ? 1 : -1;
                        pixels[i] = Math.max(0, Math.min(255, (pixels[i] | 0) + delta));
                      }
                    }
                  } catch (e) {}
                  return result;
                };
                camouflage(w, "readPixels", native.length);
                proto.readPixels = w;
              }
            };
            if (typeof WebGLRenderingContext !== "undefined") patchPrototype(WebGLRenderingContext.prototype);
            if (typeof WebGL2RenderingContext !== "undefined") patchPrototype(WebGL2RenderingContext.prototype);
          } catch (e) {}
        })();
        """#

    /// 语音列表轮转（AdsPower 指纹模块）：getVoices 顺序按种子旋转。
    private static let voicesLayer = #"""
        // Speech voices rotation (AdsPower fingerprint module): the voice
        // list order is a fingerprint input; rotate it by a seed-derived
        // offset. The patch lands on the speechSynthesis instance once at
        // least two voices exist (voices load asynchronously), listening
        // for voiceschanged plus timed retries, like the original.
        // __HB_SEED is in scope.
        (() => {
          try {
            if (typeof __HB_SPEECH === "boolean" && !__HB_SPEECH) return;
            if (window.__hbVoicesPatched) return;
            if (!window.speechSynthesis || !window.SpeechSynthesis) return;
            window.__hbVoicesPatched = true;
            const SEED = (typeof __HB_SEED === "number" ? __HB_SEED : 0) >>> 0;
            if (!SEED) return;
            const synthesis = window.speechSynthesis;
            const nativeGetVoices = SpeechSynthesis.prototype.getVoices;
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const rotate = (native) => {
              if (!native || !native.length) return native || [];
              if (native.length === 1) return native;
              const voices = Array.prototype.slice.call(native);
              const offset = (Math.abs(SEED) % (voices.length - 1)) + 1;
              const rotated = voices.slice(offset).concat(voices.slice(0, offset));
              rotated.item = (index) => rotated[index] || null;
              return rotated;
            };
            let patched = false;
            const refreshPageHandler = () => {
              try {
                const handler = synthesis.onvoiceschanged;
                if (typeof handler !== "function") return false;
                handler.call(synthesis);
                return true;
              } catch (e) { return false; }
            };
            const patchWhenReady = () => {
              let native;
              try { native = nativeGetVoices.call(synthesis); } catch (e) { return false; }
              if (!native || native.length < 2) return false;
              if (!patched) {
                const w = function () {
                  try { return rotate(nativeGetVoices.call(synthesis)); }
                  catch (e) { return nativeGetVoices.call(synthesis); }
                };
                try { Object.defineProperty(w, "name", { value: "getVoices" }); } catch (e) {}
                if (reg) { try { reg(w, "function getVoices() { [native code] }"); } catch (e) {} }
                try { synthesis.getVoices = w; } catch (e) { return false; }
                patched = true;
              }
              return true;
            };
            const kick = () => { if (patchWhenReady()) refreshPageHandler(); };
            try { synthesis.addEventListener("voiceschanged", kick); } catch (e) {}
            [0, 200, 600, 1200, 2500, 4000].forEach((ms) => setTimeout(kick, ms));
          } catch (e) {}
        })();
        """#

    /// 媒体设备 ID 别名（AdsPower 指纹模块）：enumerateDevices 返回种子
    /// 派生的别名 ID，getUserMedia/track 约束双向映射回真实 ID。
    /// 属于引擎后脚本（要包住引擎自己的 getUserMedia 包装）。
    private static let mediaLayer = #"""
        // Media device ID aliasing (AdsPower fingerprint module,
        // post-engine script): real deviceId/groupId values are stable
        // hardware identifiers; pages see seed-derived aliases instead.
        // enumerateDevices results are cloned with aliased IDs, getUserMedia
        // constraints are mapped back to the native IDs before the call
        // (this layer wraps the engine's own getUserMedia wrapper, which
        // stays in the chain), and track settings/capabilities/constraints
        // are mapped on the way out/in. __HB_SEED is in scope.
        (() => {
          try {
            if (typeof __HB_MEDIA_SPOOF !== "undefined" && !__HB_MEDIA_SPOOF) return;
            const SEED = (typeof __HB_SEED === "number" ? __HB_SEED : 0) >>> 0;
            if (!SEED) return;
            if (typeof navigator === "undefined" || !navigator.mediaDevices
                || typeof navigator.mediaDevices.enumerateDevices !== "function") return;
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const camouflage = (fn, name, len) => {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
              else {
                try { fn.toString = function () { return "function " + name + "() { [native code] }"; }; } catch (e) {}
              }
            };
            const mediaDevices = navigator.mediaDevices;
            const nativeEnumerate = mediaDevices.enumerateDevices.bind(mediaDevices);
            const nativeToAlias = new Map();
            const aliasToNative = new Map();
            const alias = (id, namespace) => {
              // Empty IDs preserve the browser's pre-permission visibility.
              if (!id || id === "default" || id === "communications") return id;
              const key = namespace + ":" + id;
              if (!nativeToAlias.has(key)) {
                const words = [0, 1, 2, 3].map((index) => {
                  let hash = (SEED ^ Math.imul(index + 1, 2654435761)) >>> 0;
                  const text = SEED + ":" + key;
                  for (let i = 0; i < text.length; i++) hash = Math.imul(hash ^ text.charCodeAt(i), 16777619) >>> 0;
                  return hash.toString(16).padStart(8, "0");
                });
                const value = words.join("");
                nativeToAlias.set(key, value);
                aliasToNative.set(value, id);
              }
              return nativeToAlias.get(key);
            };
            const mapId = (value, toNative, namespace) => {
              if (typeof value === "string") return toNative ? (aliasToNative.get(value) || value) : alias(value, namespace);
              if (Array.isArray(value)) return value.map((item) => mapId(item, toNative, namespace));
              if (value && typeof value === "object") {
                const result = { ...value };
                for (const key of ["exact", "ideal"]) {
                  if (key in result) result[key] = mapId(result[key], toNative, namespace);
                }
                return result;
              }
              return value;
            };
            const mapConstraints = (constraints, toNative) => {
              if (!constraints || typeof constraints !== "object") return constraints;
              const result = { ...constraints };
              for (const key of ["deviceId", "groupId"]) {
                if (key in result) result[key] = mapId(result[key], toNative, key);
              }
              if (Array.isArray(result.advanced)) {
                result.advanced = result.advanced.map((item) => mapConstraints(item, toNative));
              }
              return result;
            };
            const rememberDevices = (devices) => {
              for (const device of devices) {
                alias(device.deviceId, "deviceId");
                alias(device.groupId, "groupId");
              }
              return devices;
            };
            const wEnumerate = async function () {
              const devices = rememberDevices(await nativeEnumerate());
              return devices.map((device) => {
                const values = {
                  deviceId: alias(device.deviceId, "deviceId"),
                  kind: device.kind,
                  label: device.label,
                  groupId: alias(device.groupId, "groupId")
                };
                const clone = Object.create(Object.getPrototypeOf(device));
                for (const [key, value] of Object.entries(values)) {
                  Object.defineProperty(clone, key, { enumerable: true, configurable: true, value });
                }
                Object.defineProperty(clone, "toJSON", { value: () => ({ ...values }) });
                if (typeof device.getCapabilities === "function") {
                  const capFn = () => mapConstraints(device.getCapabilities(), false);
                  camouflage(capFn, "getCapabilities", 0);
                  Object.defineProperty(clone, "getCapabilities", { value: capFn });
                }
                return clone;
              });
            };
            camouflage(wEnumerate, "enumerateDevices", 0);
            mediaDevices.enumerateDevices = wEnumerate;
            const refreshDevices = async () => {
              try { rememberDevices(await nativeEnumerate()); } catch (e) {}
            };
            // Prototype-level so the engine's getUserMedia wrapper (installed
            // on the prototype before this script runs) stays in the chain:
            // constraints are de-aliased first, then the engine takes over.
            if (typeof MediaDevices !== "undefined" && typeof MediaDevices.prototype.getUserMedia === "function") {
              const prevGetUserMedia = MediaDevices.prototype.getUserMedia;
              const wGetUserMedia = async function (constraints) {
                await refreshDevices();
                if (!constraints || typeof constraints !== "object") {
                  return prevGetUserMedia.apply(this, arguments);
                }
                const mapped = { ...constraints };
                for (const kind of ["audio", "video"]) {
                  if (kind in mapped) mapped[kind] = mapConstraints(mapped[kind], true);
                }
                return prevGetUserMedia.call(this, mapped);
              };
              camouflage(wGetUserMedia, "getUserMedia", prevGetUserMedia.length);
              MediaDevices.prototype.getUserMedia = wGetUserMedia;
            }
            if (typeof MediaStreamTrack !== "undefined" && MediaStreamTrack.prototype) {
              const trackProto = MediaStreamTrack.prototype;
              for (const method of ["getSettings", "getCapabilities", "getConstraints"]) {
                const original = trackProto[method];
                if (typeof original === "function") {
                  const w = function () { return mapConstraints(original.apply(this, arguments), false); };
                  camouflage(w, method, original.length);
                  trackProto[method] = w;
                }
              }
              const originalApply = trackProto.applyConstraints;
              if (typeof originalApply === "function") {
                const wApply = async function (constraints) {
                  await refreshDevices();
                  return originalApply.call(this, mapConstraints(constraints, true));
                };
                camouflage(wApply, "applyConstraints", originalApply.length);
                trackProto.applyConstraints = wApply;
              }
            }
          } catch (e) {}
        })();
        """#

    /// 地理定位（AdsPower 方式，引擎后脚本）：直接按环境坐标应答
    /// getCurrentPosition/watchPosition（手动坐标优先，其次出口定位），
    /// 精度 50000 与 AdsPower 一致。
    private static let geoLayer = #"""
        // Geolocation provider (AdsPower approach, post-engine script):
        // serves the profile position — manual coordinates when set, else
        // the exit-IP detection — with the same coarse accuracy (50000)
        // AdsPower reports, instead of the engine's native bridge which
        // Hinata never answers (requests used to fail outright). Replaces
        // the Geolocation prototype methods outright, so it must run AFTER
        // the fingerprint engine, which wraps them first.
        // __HB_GEO_LAT / __HB_GEO_LON are in scope.
        (() => {
          try {
            const LAT = (typeof __HB_GEO_LAT === "number") ? __HB_GEO_LAT : NaN;
            const LON = (typeof __HB_GEO_LON === "number") ? __HB_GEO_LON : NaN;
            const GEO_OFF = (typeof __HB_GEO_OFF !== "undefined" && !!__HB_GEO_OFF);
            if (!GEO_OFF && (!Number.isFinite(LAT) || !Number.isFinite(LON))) return;
            if (typeof Geolocation === "undefined" || !Geolocation.prototype) return;
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const camouflage = (fn, name, len) => {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
            };
            const failure = (code, message) => ({
              code, message,
              PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3
            });
            const position = () => ({
              coords: {
                latitude: LAT, longitude: LON, accuracy: 50000,
                altitude: null, altitudeAccuracy: null, heading: null, speed: null
              },
              timestamp: Date.now()
            });
            const blocked = () => {
              if (window.isSecureContext === false) return failure(1, "Only secure origins are allowed to access geolocation");
              try {
                const policy = document.permissionsPolicy || document.featurePolicy;
                if (policy && typeof policy.allowsFeature === "function" && !policy.allowsFeature("geolocation")) {
                  return failure(1, "Geolocation is disabled by the permissions policy");
                }
              } catch (e) {}
              return null;
            };
            const serve = (success, error, options) => {
              if (GEO_OFF) { if (typeof error === "function") setTimeout(() => error(failure(1, "User denied Geolocation")), 0); return; }
              const denied = blocked();
              if (denied) { if (typeof error === "function") setTimeout(() => error(denied), 0); return; }
              const timeout = options && typeof options.timeout === "number" ? options.timeout : Infinity;
              if (timeout === 0) {
                if (typeof error === "function") setTimeout(() => error(failure(3, "Timeout expired")), 0);
                return;
              }
              if (typeof success === "function") setTimeout(() => success(position()), 0);
            };
            const wGet = function (success, error, options) { serve(success, error, options); };
            camouflage(wGet, "getCurrentPosition", 1);
            const watches = new Map();
            let nextWatch = 1;
            const wWatch = function (success, error, options) {
              const id = nextWatch++;
              serve(success, error, options);
              if (GEO_OFF) return id;
              const timer = setInterval(() => serve(success, error, options), 10000);
              watches.set(id, timer);
              return id;
            };
            camouflage(wWatch, "watchPosition", 1);
            const wClear = function (id) {
              const timer = watches.get(id);
              if (timer) { clearInterval(timer); watches.delete(id); }
            };
            camouflage(wClear, "clearWatch", 1);
            Geolocation.prototype.getCurrentPosition = wGet;
            Geolocation.prototype.watchPosition = wWatch;
            Geolocation.prototype.clearWatch = wClear;
          } catch (e) {}
        })();
        """#

    /// 核心值层：navigator 的 platform/hardwareConcurrency/deviceMemory、
    /// Screen 几何与 devicePixelRatio 按环境值定义（页面 + Worker)。
    private static let coreLayer = #"""
        // Core navigator/screen values (replaces the AdsPower engine's config
        // application — Mitchell 2026-12-03: AdsPower out, AdsPower approach
        // in; AdsPower likewise sets these as per-profile getters/values).
        // Page + workers: Navigator/WorkerNavigator platform,
        // hardwareConcurrency, deviceMemory; page-only Screen geometry and
        // devicePixelRatio. Values arrive as consts from the profile.
        // __HB_PLATFORM __HB_HW __HB_MEM __HB_SCREEN_W __HB_SCREEN_H
        // __HB_DPR are in scope.
        (() => {
          try {
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const defGet = (proto, key, value) => {
              if (!proto) return;
              try {
                const getter = function () { return value; };
                try { Object.defineProperty(getter, "name", { value: "get " + key }); } catch (e) {}
                if (reg) { try { reg(getter, "function get " + key + "() { [native code] }"); } catch (e) {} }
                Object.defineProperty(proto, key, { configurable: true, enumerable: true, get: getter });
              } catch (e) {}
            };
            const PLATFORM = (typeof __HB_PLATFORM === "string") ? __HB_PLATFORM : "";
            const HW = (typeof __HB_HW === "number") ? __HB_HW : 0;
            const MEM = (typeof __HB_MEM === "number") ? __HB_MEM : 0;
            const navProto = (typeof Navigator !== "undefined") ? Navigator.prototype
              : (typeof WorkerNavigator !== "undefined" ? WorkerNavigator.prototype : null);
            if (navProto) {
              if (PLATFORM) defGet(navProto, "platform", PLATFORM);
              if (HW > 0) defGet(navProto, "hardwareConcurrency", HW);
              if (MEM > 0) defGet(navProto, "deviceMemory", MEM);
            }
            // Workers have a separate WorkerNavigator prototype; cover both.
            if (typeof WorkerNavigator !== "undefined" && WorkerNavigator.prototype !== navProto) {
              if (PLATFORM) defGet(WorkerNavigator.prototype, "platform", PLATFORM);
              if (HW > 0) defGet(WorkerNavigator.prototype, "hardwareConcurrency", HW);
              if (MEM > 0) defGet(WorkerNavigator.prototype, "deviceMemory", MEM);
            }
            // navigator.language/languages + Intl default timezone: these
            // were the AdsPower engine's job (it read them from __FP_CONFIG);
            // with the engine gone this layer owns them. AdsPower leaves
            // navigator.language to WebKit, but Hinata has spoofed it all
            // along and dropping it would regress every detector that reads
            // it — so the getters are defined from LOC, and DateTimeFormat
            // gets its default timeZone filled from __HB_TZ (the driver
            // already fills the default locale).
            const LOCALE = (typeof LOC === "string" && LOC) ? LOC : "";
            if (LOCALE && navProto) {
              const short = LOCALE.split("-")[0];
              const langs = Object.freeze(short && short !== LOCALE ? [LOCALE, short] : [LOCALE]);
              defGet(navProto, "language", LOCALE);
              defGet(navProto, "languages", langs);
              if (typeof WorkerNavigator !== "undefined" && WorkerNavigator.prototype !== navProto) {
                defGet(WorkerNavigator.prototype, "language", LOCALE);
                defGet(WorkerNavigator.prototype, "languages", langs);
              }
            }
            // Do Not Track (AdsPower carries doNotTrack in its launch
            // config): "1" when the profile enables it, null otherwise —
            // matching Safari's own representation.
            try {
              const dnt = (typeof __HB_DNT === "boolean" && __HB_DNT) ? "1" : null;
              if (navProto) defGet(navProto, "doNotTrack", dnt);
              if (typeof WorkerNavigator !== "undefined" && WorkerNavigator.prototype !== navProto) {
                defGet(WorkerNavigator.prototype, "doNotTrack", dnt);
              }
            } catch (e) {}
            const TZ = (typeof __HB_TZ === "string" && __HB_TZ) ? __HB_TZ : "";
            if (TZ && typeof Intl !== "undefined" && typeof Intl.DateTimeFormat === "function") {
              try {
                const CurrentDTF = Intl.DateTimeFormat;
                const mergeTZ = (options) => {
                  const o = (options && typeof options === "object") ? options : {};
                  if (o.timeZone !== undefined && o.timeZone !== null && o.timeZone !== "") return o;
                  return Object.assign({}, o, { timeZone: TZ });
                };
                const DTFProxy = new Proxy(CurrentDTF, {
                  construct(target, args) {
                    return Reflect.construct(target, [args[0], mergeTZ(args[1])], target);
                  },
                  apply(target, thisArg, args) {
                    return Reflect.apply(target, thisArg, [args[0], mergeTZ(args[1])]);
                  }
                });
                if (reg) { try { reg(DTFProxy, "function DateTimeFormat() { [native code] }"); } catch (e) {} }
                Intl.DateTimeFormat = DTFProxy;
              } catch (e) {}
            }
            // automaticScreenResolution (AdsPower): when on, the real screen
            // geometry is left untouched — no spoofed width/height/DPR.
            const SCREEN_AUTO = (typeof __HB_SCREEN_AUTO === "boolean") ? __HB_SCREEN_AUTO : false;
            if (!SCREEN_AUTO && typeof window !== "undefined" && typeof Screen !== "undefined") {
              const W = (typeof __HB_SCREEN_W === "number") ? __HB_SCREEN_W : 0;
              const H = (typeof __HB_SCREEN_H === "number") ? __HB_SCREEN_H : 0;
              if (W > 0 && H > 0) {
                defGet(Screen.prototype, "width", W);
                defGet(Screen.prototype, "height", H);
                defGet(Screen.prototype, "availWidth", W);
                defGet(Screen.prototype, "availHeight", H);
                defGet(Screen.prototype, "colorDepth", 24);
                defGet(Screen.prototype, "pixelDepth", 24);
              }
              const DPR = (typeof __HB_DPR === "number") ? __HB_DPR : 0;
              if (DPR > 0) {
                try {
                  const getter = function () { return DPR; };
                  try { Object.defineProperty(getter, "name", { value: "get devicePixelRatio" }); } catch (e) {}
                  if (reg) { try { reg(getter, "function get devicePixelRatio() { [native code] }"); } catch (e) {} }
                  Object.defineProperty(window, "devicePixelRatio", { configurable: true, enumerable: true, get: getter });
                } catch (e) {}
              }
            }
          } catch (e) {}
        })();
        """#

    /// WebRTC(AdsPower 式）:disabled = 构造器强制 iceServers 空 + relay;
    /// altered = host 候选改写假局域网地址、srflx 改写出口 IP(SDP + 事件）;
    /// real = 不处理。
    private static let webrtcLayer = #"""
        // WebRTC handling by profile mode (replaces the AdsPower engine's
        // WebRTC machinery after Mitchell's 2026-12-03 switch to AdsPower):
        //  - "disabled": AdsPower's own module — the RTCPeerConnection
        //    constructor is wrapped to force iceServers: [] and
        //    iceTransportPolicy: "relay", so no local candidates ever leak.
        //  - "altered": host candidates are rewritten to a seed-derived
        //    fake LAN address and srflx candidates to the exit IP, both in
        //    createOffer/createAnswer SDP and in icecandidate events, so
        //    the real local/public addresses never reach the page.
        //  - "real": untouched.
        // __HB_WEBRTC_MODE __HB_WEBRTC_IP __HB_WEBRTC_LOCAL __HB_SEED in scope.
        (() => {
          try {
            const MODE = (typeof __HB_WEBRTC_MODE === "string") ? __HB_WEBRTC_MODE : "real";
            if (!MODE || MODE === "real") return;
            if (typeof RTCPeerConnection === "undefined") return;
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const camouflage = (fn, name, len) => {
              try { Object.defineProperty(fn, "name", { value: name }); } catch (e) {}
              if (typeof len === "number") {
                try { Object.defineProperty(fn, "length", { value: len }); } catch (e) {}
              }
              if (reg) { try { reg(fn, "function " + name + "() { [native code] }"); } catch (e) {} }
            };
            const NativePC = RTCPeerConnection;

            if (MODE === "disabled") {
              const WrappedPC = function (configuration) {
                const forced = Object.assign({}, configuration || {}, {
                  iceServers: [], iceTransportPolicy: "relay"
                });
                return new NativePC(forced);
              };
              try { Object.defineProperty(WrappedPC, "name", { value: "RTCPeerConnection" }); } catch (e) {}
              try { Object.defineProperty(WrappedPC, "length", { value: NativePC.length }); } catch (e) {}
              WrappedPC.prototype = NativePC.prototype;
              if (typeof NativePC.generateCertificate === "function") {
                WrappedPC.generateCertificate = NativePC.generateCertificate;
              }
              if (reg) { try { reg(WrappedPC, "function RTCPeerConnection() { [native code] }"); } catch (e) {} }
              window.RTCPeerConnection = WrappedPC;
              if (typeof webkitRTCPeerConnection !== "undefined") {
                try { window.webkitRTCPeerConnection = WrappedPC; } catch (e) {}
              }
              return;
            }

            if (MODE === "altered") {
              const EXIT_IP = (typeof __HB_WEBRTC_IP === "string") ? __HB_WEBRTC_IP : "";
              const LOCAL_IP = (typeof __HB_WEBRTC_LOCAL === "string" && __HB_WEBRTC_LOCAL)
                ? __HB_WEBRTC_LOCAL : "192.168.1.12";
              const rewriteCandidate = (candidate) => {
                if (typeof candidate !== "string" || !candidate) return candidate;
                return candidate.replace(
                  /candidate:(\S+) (\d+) (udp|tcp) (\d+) (\S+) (\d+) typ (host|srflx|relay|prflx)/i,
                  (m, foundation, component, transport, priority, address, port, type) => {
                    let addr = address;
                    if (type === "host") addr = LOCAL_IP;
                    else if ((type === "srflx" || type === "prflx") && EXIT_IP) addr = EXIT_IP;
                    else return m;
                    return "candidate:" + foundation + " " + component + " " + transport + " "
                      + priority + " " + addr + " " + port + " typ " + type;
                  });
              };
              const rewriteSDP = (sdp) => {
                if (typeof sdp !== "string") return sdp;
                return sdp.split("\r\n").map((line) => {
                  if (line.startsWith("a=candidate:")) return "a=" + rewriteCandidate(line.slice(2));
                  return line;
                }).join("\r\n");
              };
              const patchDescription = (desc) => {
                if (!desc || typeof desc.sdp !== "string") return desc;
                try {
                  return new RTCSessionDescription({ type: desc.type, sdp: rewriteSDP(desc.sdp) });
                } catch (e) { return desc; }
              };
              const proto = NativePC.prototype;
              for (const method of ["createOffer", "createAnswer"]) {
                const native = proto[method];
                if (typeof native !== "function") continue;
                const w = function () {
                  const p = native.apply(this, arguments);
                  if (p && typeof p.then === "function") return p.then(patchDescription);
                  return p;
                };
                camouflage(w, method, native.length);
                proto[method] = w;
              }
              // icecandidate events: wrap addEventListener and onicecandidate
              // per instance inside the constructor wrapper.
              const WrappedPC = function (configuration) {
                const pc = new NativePC(configuration);
                const nativeAdd = pc.addEventListener.bind(pc);
                pc.addEventListener = function (type, listener, options) {
                  if (type === "icecandidate" && typeof listener === "function") {
                    const wrapped = function (event) {
                      try {
                        if (event && event.candidate && event.candidate.candidate) {
                          const c = event.candidate;
                          const rewritten = rewriteCandidate(c.candidate);
                          if (rewritten !== c.candidate) {
                            const clone = new RTCIceCandidate({
                              candidate: rewritten,
                              sdpMid: c.sdpMid,
                              sdpMLineIndex: c.sdpMLineIndex,
                              usernameFragment: c.usernameFragment
                            });
                            return listener.call(this, { type: "icecandidate", candidate: clone, target: pc });
                          }
                        }
                      } catch (e) {}
                      return listener.call(this, event);
                    };
                    return nativeAdd(type, wrapped, options);
                  }
                  return nativeAdd(type, listener, options);
                };
                camouflage(pc.addEventListener, "addEventListener", 2);
                return pc;
              };
              try { Object.defineProperty(WrappedPC, "name", { value: "RTCPeerConnection" }); } catch (e) {}
              try { Object.defineProperty(WrappedPC, "length", { value: NativePC.length }); } catch (e) {}
              WrappedPC.prototype = NativePC.prototype;
              if (typeof NativePC.generateCertificate === "function") {
                WrappedPC.generateCertificate = NativePC.generateCertificate;
              }
              if (reg) { try { reg(WrappedPC, "function RTCPeerConnection() { [native code] }"); } catch (e) {} }
              window.RTCPeerConnection = WrappedPC;
              if (typeof webkitRTCPeerConnection !== "undefined") {
                try { window.webkitRTCPeerConnection = WrappedPC; } catch (e) {}
              }
            }
          } catch (e) {}
        })();
        """#

    /// 摄像头视频源（AdsPower 的 camera 模块）：环境里配了视频 URL 时，
    /// getUserMedia 的视频轨用该视频的 captureStream 代替真实摄像头。
    private static let cameraLayer = #"""
        // Camera video source (AdsPower's camera module): when the profile
        // configures a camera video URL, getUserMedia({video}) returns a
        // stream captured from a hidden looping <video> playing that URL
        // instead of the real camera. Audio still comes from the native
        // call when requested. Any failure falls back to the native
        // getUserMedia untouched. __HB_CAMERA_URL in scope ("" = off).
        (() => {
          try {
            const URL_ = (typeof __HB_CAMERA_URL === "string") ? __HB_CAMERA_URL : "";
            if (!URL_) return;
            if (!navigator.mediaDevices || typeof navigator.mediaDevices.getUserMedia !== "function") return;
            let reg = null;
            try { reg = Function.prototype.toString.__hbReg || null; } catch (e) {}
            const nativeGUM = navigator.mediaDevices.getUserMedia;
            const makeFakeStream = async () => {
              const v = document.createElement("video");
              v.muted = true; v.loop = true; v.playsInline = true;
              v.setAttribute("playsinline", "");
              v.style.cssText = "position:fixed;left:-9999px;top:-9999px;width:2px;height:2px;opacity:0;pointer-events:none;";
              v.src = URL_;
              document.documentElement.appendChild(v);
              await v.play();
              if (typeof v.captureStream !== "function") throw new Error("no captureStream");
              return v.captureStream();
            };
            const wrapped = async function (constraints) {
              const c = constraints || {};
              if (!c.video) return nativeGUM.call(navigator.mediaDevices, constraints);
              try {
                const fake = await makeFakeStream();
                const tracks = fake.getVideoTracks().slice();
                if (c.audio) {
                  try {
                    const nativeStream = await nativeGUM.call(navigator.mediaDevices, { audio: c.audio });
                    for (const t of nativeStream.getAudioTracks()) tracks.push(t);
                  } catch (e) { /* audio optional: continue video-only */ }
                }
                return new MediaStream(tracks);
              } catch (e) {
                return nativeGUM.call(navigator.mediaDevices, constraints);
              }
            };
            try { Object.defineProperty(wrapped, "name", { value: "getUserMedia" }); } catch (e) {}
            try { Object.defineProperty(wrapped, "length", { value: nativeGUM.length }); } catch (e) {}
            if (reg) { try { reg(wrapped, "function getUserMedia() { [native code] }"); } catch (e) {} }
            navigator.mediaDevices.getUserMedia = wrapped;
          } catch (e) {}
        })();
        """#

    private static let noiseLayer = #"""
        // Seeded fingerprint noise — canvas + audio (AdsPower fingerprint
        // module: canvasID/audioID are independent per-item seeds, not one
        // shared seed; 0 = that item's noise disabled).
        // Runs inside languageLayer() after the Intl driver (page) and inside
        // the worker bootstrap. __HB_SEED, __HB_CANVAS_ID, __HB_AUDIO_ID,
        // __HB_CANVAS_NOISE, __HB_AUDIO_NOISE are in scope.
        // Deterministic per seed: same content -> same output within a
        // session; a different seed -> a different canvas/audio hash.
        // Wrappers are registered with the Intl driver's camouflage
        // registrar (Function.prototype.toString.__hbReg) so their
        // toString stays native-looking, and keep the original name.
        (() => {
          try {
            var SEED = (typeof __HB_SEED === "number" ? __HB_SEED : 0) >>> 0;
            var CSEED = (typeof __HB_CANVAS_ID === "number" && __HB_CANVAS_ID ? __HB_CANVAS_ID : SEED) >>> 0;
            var ASEED = (typeof __HB_AUDIO_ID === "number" && __HB_AUDIO_ID ? __HB_AUDIO_ID : SEED) >>> 0;
            var CNOISE = (typeof __HB_CANVAS_NOISE === "number" ? __HB_CANVAS_NOISE : 1) !== 0;
            var ANOISE = (typeof __HB_AUDIO_NOISE === "number" ? __HB_AUDIO_NOISE : 1) !== 0;
            if (!CSEED && !ASEED) return;
            if (!CNOISE && !ANOISE) return;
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
              var rand = mulberry((CSEED ^ Math.imul(w, 2654435761) ^ Math.imul(h, 40503)) >>> 0);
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
            if (CNOISE && typeof CanvasRenderingContext2D !== "undefined") wrapGetImageData(CanvasRenderingContext2D.prototype, "page");
            if (CNOISE && typeof OffscreenCanvasRenderingContext2D !== "undefined") wrapGetImageData(OffscreenCanvasRenderingContext2D.prototype, "off");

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
            if (CNOISE && typeof HTMLCanvasElement !== "undefined") {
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
            if (CNOISE && typeof OffscreenCanvas !== "undefined" && typeof OffscreenCanvas.prototype.convertToBlob === "function") {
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
            // Analyser frequency data gets the AdsPower-style epsilon too.
            if (ANOISE && typeof AnalyserNode !== "undefined" && typeof AnalyserNode.prototype.getFloatFrequencyData === "function") {
              var nproto = AnalyserNode.prototype;
              var origFloatFreq = nproto.getFloatFrequencyData;
              var wFloatFreq = function (array) {
                var result = origFloatFreq.apply(this, arguments);
                try {
                  if (array) {
                    for (var i = 0; i < array.length; i++) {
                      var t = (ASEED ^ Math.imul(i + 1, 2654435761) ^ 0x85ebca6b) >>> 0;
                      t = Math.imul(t ^ (t >>> 15), 2246822519);
                      t = (t ^ (t >>> 13)) >>> 0;
                      array[i] = array[i] + (((t % 2001) - 1000) / 1000) * 0.00001;
                    }
                  }
                } catch (e) {}
                return result;
              };
              camouflage(wFloatFreq, "getFloatFrequencyData", origFloatFreq.length);
              nproto.getFloatFrequencyData = wFloatFreq;
            }
            // Epsilon noise on getChannelData, once per (buffer, channel):
            // deterministic from the seed, far below audibility.
            if (ANOISE && typeof AudioBuffer !== "undefined" && typeof AudioBuffer.prototype.getChannelData === "function") {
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
                      var rand = mulberry((ASEED ^ Math.imul((channel | 0) + 1, 2246822519) ^ Math.imul(data.length, 3266489917)) >>> 0);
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
    /// （注入拼装要与 AdsPower 逐字一致：配置 + 引擎一个脚本，其余各自独立）。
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



}

