(function () {
  'use strict';
  const N = globalThis.__coda_native__;
  if (!N) {
    throw new Error('__coda_native__ bridge is missing');
  }
  try { delete globalThis.__coda_native__; } catch (_) {}
  const scriptInfo = JSON.parse(globalThis.__coda_setup_json__ || '{}');
  try { delete globalThis.__coda_setup_json__; } catch (_) {}

  const sync = (name, args) => {
    const res = JSON.parse(N.syncJson(name, JSON.stringify(args || [])));
    if (!res.ok) throw new Error((res.error && res.error.message) || 'Host error');
    return res.value;
  };
  const send = (action, data) => {
    N.asyncJson('lx.' + action, 0, JSON.stringify([data === undefined ? null : data]));
  };

  const MAX_TEXT = 4 * 1024 * 1024;
  const checked = (text) => {
    if (typeof text === 'string' && text.length > MAX_TEXT) throw new Error('Input too long');
    return text;
  };

  const utf8Encode = (text) => {
    const bytes = [];
    for (let i = 0; i < text.length; i++) {
      let code = text.charCodeAt(i);
      if (code >= 0xd800 && code < 0xdc00 && i + 1 < text.length) {
        const next = text.charCodeAt(i + 1);
        if (next >= 0xdc00 && next < 0xe000) {
          code = 0x10000 + ((code - 0xd800) << 10) + (next - 0xdc00);
          i++;
        }
      }
      if (code < 0x80) bytes.push(code);
      else if (code < 0x800) bytes.push(0xc0 | (code >> 6), 0x80 | (code & 63));
      else if (code < 0x10000) bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 63), 0x80 | (code & 63));
      else bytes.push(0xf0 | (code >> 18), 0x80 | ((code >> 12) & 63), 0x80 | ((code >> 6) & 63), 0x80 | (code & 63));
    }
    return bytes;
  };
  const utf8Decode = (bytes) => {
    let out = '';
    for (let i = 0; i < bytes.length;) {
      const b = bytes[i];
      let code;
      if (b < 0x80) { code = b; i += 1; }
      else if (b >= 0xf0) { code = ((b & 7) << 18) | ((bytes[i + 1] & 63) << 12) | ((bytes[i + 2] & 63) << 6) | (bytes[i + 3] & 63); i += 4; }
      else if (b >= 0xe0) { code = ((b & 15) << 12) | ((bytes[i + 1] & 63) << 6) | (bytes[i + 2] & 63); i += 3; }
      else if (b >= 0xc0) { code = ((b & 31) << 6) | (bytes[i + 1] & 63); i += 2; }
      else { code = 0xfffd; i += 1; }
      out += String.fromCodePoint(code);
    }
    return out;
  };
  const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const B64_MAP = new Int16Array(128);
  B64_MAP.fill(-1);
  for (let i = 0; i < B64.length; i++) B64_MAP[B64.charCodeAt(i)] = i;
  B64_MAP[45] = 62;
  B64_MAP[95] = 63;
  const nativeBtoa = typeof globalThis.btoa === 'function' ? globalThis.btoa.bind(globalThis) : null;
  const nativeAtob = typeof globalThis.atob === 'function' ? globalThis.atob.bind(globalThis) : null;
  const b64Encode = (bytes) => {
    if (!bytes || bytes.length === 0) return '';
    if (nativeBtoa) {
      try {
        const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
        const parts = [];
        for (let i = 0; i < arr.length; i += 8192) {
          parts.push(String.fromCharCode.apply(null, arr.subarray(i, Math.min(arr.length, i + 8192))));
        }
        return nativeBtoa(parts.join(''));
      } catch (_) {}
    }
    const parts = [];
    let block = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
      block += B64[(n >> 18) & 63] + B64[(n >> 12) & 63] +
        (i + 1 < bytes.length ? B64[(n >> 6) & 63] : '=') +
        (i + 2 < bytes.length ? B64[n & 63] : '=');
      if (block.length >= 4096) { parts.push(block); block = ''; }
    }
    if (block.length > 0) parts.push(block);
    return parts.join('');
  };
  const b64Decode = (text) => {
    const raw = String(text || '');
    if (raw.length === 0) return new Uint8Array(0);
    if (nativeAtob) {
      try {
        const normalized = raw.indexOf('-') >= 0 || raw.indexOf('_') >= 0
          ? raw.replace(/-/g, '+').replace(/_/g, '/')
          : raw;
        const bin = nativeAtob(normalized);
        const out = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
        return out;
      } catch (_) {}
    }
    const maxLen = ((raw.length + 3) >> 2) * 3;
    const temp = new Uint8Array(maxLen);
    let outPos = 0;
    let buffer = 0;
    let bits = 0;
    for (let i = 0; i < raw.length; i++) {
      const code = raw.charCodeAt(i);
      if (code === 61) break;
      if (code >= 128) continue;
      const idx = B64_MAP[code];
      if (idx < 0) continue;
      buffer = (buffer << 6) | idx;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        temp[outPos++] = (buffer >> bits) & 0xff;
      }
    }
    return outPos === temp.length ? temp : temp.slice(0, outPos);
  };
  const toBytes = (data) => {
    if (typeof data === 'string') return utf8Encode(data);
    if (Array.isArray(data) || ArrayBuffer.isView(data)) return Array.from(data);
    if (data instanceof ArrayBuffer) return Array.from(new Uint8Array(data));
    throw new Error('Unsupported data type: ' + typeof data);
  };

  // Timers
  const timers = new Map();
  let timerSeq = 1;
  const setTimeout_ = function (callback, delay) {
    if (typeof callback !== 'function') throw new Error('callback required a function');
    const id = timerSeq++;
    const args = Array.prototype.slice.call(arguments, 2);
    timers.set(id, { callback: callback, args: args, repeat: 0 });
    sync('timer', [id, Math.max(0, Number(delay) || 0)]);
    return id;
  };
  const setInterval_ = function (callback, delay) {
    if (typeof callback !== 'function') throw new Error('callback required a function');
    const id = timerSeq++;
    const args = Array.prototype.slice.call(arguments, 2);
    const interval = Math.max(10, Number(delay) || 0);
    timers.set(id, { callback: callback, args: args, repeat: interval });
    sync('timer', [id, interval]);
    return id;
  };
  const clearTimer = (id) => { timers.delete(id); };
  globalThis.__coda_timer__ = (id) => {
    const t = timers.get(id);
    if (!t) return;
    if (t.repeat) sync('timer', [id, t.repeat]); else timers.delete(id);
    try { t.callback.apply(undefined, t.args); } catch (_) {}
  };

  // HTTP requests
  const pendingRequests = new Map();
  let requestSeq = 1;
  const request = (url, options, callback) => {
    if (typeof options === 'function') { callback = options; options = {}; }
    const opts = options || {};
    const id = String(requestSeq++);
    pendingRequests.set(id, callback);
    send('request', {
      id: id,
      url: String(url),
      method: String(opts.method || 'GET').toUpperCase(),
      timeout: typeof opts.timeout === 'number' && opts.timeout > 0 ? opts.timeout : 0,
      headers: opts.headers || {},
      body: opts.body === undefined ? null : opts.body,
      form: opts.form || null,
      formData: opts.formData || null,
      binary: opts.binary === true,
    });
    return () => {
      if (pendingRequests.delete(id)) send('cancel', { id: id });
    };
  };

  globalThis.__coda_settle__ = (id, ok, payloadJson) => {
    const data = payloadJson ? JSON.parse(payloadJson) : {};
    const reqId = String(data.id || id);
    const cb = pendingRequests.get(reqId);
    if (!pendingRequests.delete(reqId) || typeof cb !== 'function') return;
    if (!ok || data.error) {
      cb(new Error(data.error || 'Request failed'), null, null);
      return;
    }
    const response = data.response || {};
    if (response.bodyBase64 != null) {
      response.body = b64Decode(response.bodyBase64);
      delete response.bodyBase64;
    } else if (typeof response.body === 'string') {
      try { response.body = JSON.parse(response.body); } catch (_) {}
    }
    cb(null, response, response.body);
  };

  // Events
  const EVENT_NAMES = { request: 'request', inited: 'inited', updateAlert: 'updateAlert' };
  const PLATFORMS = ['kw', 'kg', 'tx', 'wy', 'mg', 'qs'];
  const PLATFORM_ALIASES = { qsvip: 'qs' };
  const sourceKeys = {};
  let requestHandler = null;
  let isInited = false;
  let isAlerted = false;

  const describe = (source) => {
    if (!source || source.type !== 'music') return null;
    return {
      name: typeof source.name === 'string' ? source.name : '',
      actions: Array.isArray(source.actions) ? source.actions.filter((a) => typeof a === 'string') : [],
      qualitys: Array.isArray(source.qualitys) ? source.qualitys.filter((q) => typeof q === 'string') : [],
    };
  };
  const servesMusic = (source) => !!source && source.actions.indexOf('musicUrl') >= 0;

  const handleInited = (info) => {
    const sources = {};
    const declared = (info && info.sources) || {};
    for (let i = 0; i < PLATFORMS.length; i++) {
      const p = PLATFORMS[i];
      const src = describe(declared[p]);
      if (src) sources[p] = src;
    }
    const aliasKeys = Object.keys(PLATFORM_ALIASES);
    for (let i = 0; i < aliasKeys.length; i++) {
      const k = aliasKeys[i];
      const p = PLATFORM_ALIASES[k];
      const src = describe(declared[k]);
      if (!servesMusic(src) || servesMusic(sources[p])) continue;
      sources[p] = src;
      sourceKeys[p] = k;
    }
    send('inited', { sources: sources });
  };

  globalThis.__coda_invoke__ = (id, _sourceId, _cap, _member, argsJson) => {
    const args = argsJson ? JSON.parse(argsJson) : {};
    const fail = (err) => {
      N.settleJson(id, false, JSON.stringify({ message: String((err && err.message) || err || 'failed').slice(0, 300) }));
    };
    if (!requestHandler) return fail('The script did not register a request handler');
    try {
      const source = sourceKeys[args.source] || args.source;
      const action = args.action;
      const info = args.info;
      Promise.resolve(requestHandler.call(globalThis.lx, { source: source, action: action, info: info })).then((result) => {
        if (action !== 'musicUrl') throw new Error('Unsupported action');
        if (typeof result !== 'string' || result.length > 4096 || !/^https?:/i.test(result)) {
          const carries = (o) => o && typeof o === 'object' && typeof (o.url || o.playUrl || o.music_url) === 'string' ? o : null;
          const holder = carries(result) || carries(result && result.data) || (result && typeof result === 'object' ? result : null);
          const ekey = holder && (holder.ekey || holder.qmc2_ekey);
          const address = holder && (holder.url || holder.playUrl || holder.music_url);
          if (ekey && typeof address === 'string' && /^https?:/i.test(address) && address.length <= 4096) {
            N.settleJson(id, true, JSON.stringify({ url: address.split('#')[0] + '#coda-ekey=' + encodeURIComponent(String(ekey)) }));
            return;
          }
          const spade = holder && (holder.spade_a || holder.spadeA || holder.play_auth);
          if (!ekey && spade && typeof address === 'string' && /^https?:/i.test(address) && address.length <= 4096) {
            N.settleJson(id, true, JSON.stringify({ url: address.split('#')[0] + '#coda-spade=' + encodeURIComponent(String(spade)) }));
            return;
          }
          if (typeof address === 'string' && /^https?:/i.test(address) && address.length <= 4096) {
            N.settleJson(id, true, JSON.stringify({ url: address }));
            return;
          }
          throw new Error('Invalid music URL: ' + typeof result);
        }
        N.settleJson(id, true, JSON.stringify({ url: result }));
      }).catch(fail);
    } catch (err) {
      fail(err);
    }
  };

  const utils = {
    crypto: {
      md5(text) {
        if (typeof text !== 'string') throw new Error('param required a string');
        return sync('lx.md5', [checked(text)]);
      },
      randomBytes(size) {
        const bytes = new Uint8Array(size);
        for (let i = 0; i < size; i++) bytes[i] = Math.floor(Math.random() * 256);
        return bytes;
      },
      aesEncrypt(buffer, mode, keyBytes, iv) {
        const res = sync('lx.aesEncrypt', [
          b64Encode(toBytes(buffer)),
          b64Encode(toBytes(keyBytes)),
          iv == null ? '' : b64Encode(toBytes(iv)),
          String(mode),
        ]);
        if (res == null) throw new Error('aesEncrypt failed');
        return b64Decode(res);
      },
      rsaEncrypt(buffer, publicKey) {
        if (typeof publicKey !== 'string') throw new Error('Invalid RSA key');
        const res = sync('lx.rsaEncrypt', [b64Encode(toBytes(buffer)), publicKey]);
        if (res == null) throw new Error('rsaEncrypt failed');
        return b64Decode(res);
      },
    },
    buffer: {
      from(input, encoding) {
        if (typeof input === 'string') {
          switch (encoding) {
            case 'base64': return b64Decode(input);
            case 'hex': {
              const pairs = input.match(/.{1,2}/g) || [];
              return new Uint8Array(pairs.map((b) => parseInt(b, 16)));
            }
            case 'binary':
            case 'latin1': {
              const out = new Uint8Array(input.length);
              for (let i = 0; i < input.length; i++) out[i] = input.charCodeAt(i) & 0xff;
              return out;
            }
            default: return new Uint8Array(utf8Encode(input));
          }
        }
        if (Array.isArray(input) || ArrayBuffer.isView(input)) return new Uint8Array(input);
        if (input instanceof ArrayBuffer) return new Uint8Array(input);
        throw new Error('Unsupported input type');
      },
      bufToString(buf, format) {
        const bytes = toBytes(buf);
        switch (format) {
          case 'hex': return bytes.map((b) => b.toString(16).padStart(2, '0')).join('');
          case 'base64': return b64Encode(bytes);
          case 'binary':
          case 'latin1': return bytes.map((b) => String.fromCharCode(b)).join('');
          default: return utf8Decode(bytes);
        }
      },
    },
  };

  const lx = {
    EVENT_NAMES: EVENT_NAMES,
    request: request,
    send(eventName, data) {
      return new Promise((resolve, reject) => {
        if (eventName === EVENT_NAMES.inited) {
          if (isInited) return reject(new Error('Script is inited'));
          isInited = true;
          handleInited(data);
          return resolve();
        }
        if (eventName === EVENT_NAMES.updateAlert) {
          if (isAlerted) return reject(new Error('The update alert can only be called once.'));
          isAlerted = true;
          if (!data || typeof data.log !== 'string') return reject(new Error('log is required.'));
          send('updateAlert', {
            log: data.log.slice(0, 1024),
            updateUrl: typeof data.updateUrl === 'string' && /^https?:\/\//i.test(data.updateUrl) ? data.updateUrl.slice(0, 1024) : null,
          });
          return resolve();
        }
        return reject(new Error('The event is not supported: ' + eventName));
      });
    },
    on(eventName, handler) {
      if (eventName !== EVENT_NAMES.request) return Promise.reject(new Error('The event is not supported: ' + eventName));
      requestHandler = handler;
      return Promise.resolve();
    },
    utils: utils,
    currentScriptInfo: scriptInfo,
    version: '2.0.0',
    env: 'mobile',
  };

  const deepFreeze = (value) => {
    if (value == null || (typeof value !== 'object' && typeof value !== 'function') || Object.isFrozen(value)) return;
    Object.freeze(value);
    for (const child of Object.values(value)) deepFreeze(child);
  };
  deepFreeze(lx);
  Object.defineProperty(globalThis, 'lx', { value: lx, writable: false, configurable: false, enumerable: true });
  globalThis.setTimeout = setTimeout_;
  globalThis.clearTimeout = clearTimer;
  globalThis.setInterval = setInterval_;
  globalThis.clearInterval = clearTimer;
})();
