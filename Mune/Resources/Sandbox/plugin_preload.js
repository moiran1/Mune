(function () {
  'use strict';
  const N = globalThis.__coda_native__;
  if (!N) {
    throw new Error('__coda_native__ bridge is missing');
  }
  try { delete globalThis.__coda_native__; } catch (_) {}
  const setup = JSON.parse(globalThis.__coda_setup_json__ || '{}');
  try { delete globalThis.__coda_setup_json__; } catch (_) {}
  const freeze = Object.freeze;

  class CodaSourceError extends Error {
    constructor(code, message, details) {
      super(message || code);
      this.name = 'CodaSourceError';
      this.code = String(code || 'unknown');
      if (details !== undefined) this.details = details;
    }
  }
  function describeError(error) {
    if (error && typeof error === 'object') {
      return {
        code: error.code ? String(error.code) : (error.name === 'CodaSourceError' ? 'unknown' : 'script'),
        message: String(error.message || error),
        details: error.details === undefined ? null : safeJSON(error.details),
        stack: error.stack ? String(error.stack).slice(0, 2000) : null,
      };
    }
    return { code: 'script', message: String(error), details: null, stack: null };
  }
  function safeJSON(value) {
    try { return JSON.parse(JSON.stringify(value)); } catch (_) { return null; }
  }

  // ---------- bytes <-> base64 envelope ----------
  const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const B64_MAP = new Int16Array(128);
  B64_MAP.fill(-1);
  for (let i = 0; i < B64.length; i++) B64_MAP[B64.charCodeAt(i)] = i;
  B64_MAP[45] = 62;
  B64_MAP[95] = 63;
  const nativeBtoa = typeof globalThis.btoa === 'function' ? globalThis.btoa.bind(globalThis) : null;
  const nativeAtob = typeof globalThis.atob === 'function' ? globalThis.atob.bind(globalThis) : null;
  function bytesToB64(bytes) {
    if (!bytes || bytes.length === 0) return '';
    if (nativeBtoa) {
      try {
        const parts = [];
        for (let i = 0; i < bytes.length; i += 8192) {
          parts.push(String.fromCharCode.apply(null, bytes.subarray(i, Math.min(bytes.length, i + 8192))));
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
  }
  function b64ToBytes(text) {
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
  }
  function packArg(v) {
    if (v instanceof Uint8Array) return { __codaBytes: bytesToB64(v) };
    if (ArrayBuffer.isView(v)) return { __codaBytes: bytesToB64(new Uint8Array(v.buffer, v.byteOffset, v.byteLength)) };
    if (v instanceof ArrayBuffer) return { __codaBytes: bytesToB64(new Uint8Array(v)) };
    if (Array.isArray(v)) return v.map(packArg);
    return v;
  }
  function unpackValue(v) {
    if (v && typeof v === 'object' && !Array.isArray(v) && typeof v.__codaBytes === 'string' && Object.keys(v).length === 1) {
      return b64ToBytes(v.__codaBytes);
    }
    return v;
  }

  // ---------- bridge ----------
  const pending = new Map();
  let nextCall = 1;
  function host(name, args, onProgress) {
    return new Promise(function (resolve, reject) {
      const id = nextCall++;
      pending.set(id, { resolve: resolve, reject: reject, onProgress: onProgress });
      const packed = (args || []).map(packArg);
      N.asyncJson(name, id, JSON.stringify(packed));
    });
  }
  globalThis.__coda_settle__ = function (id, ok, valueJson) {
    const entry = pending.get(id);
    if (!entry) return;
    pending.delete(id);
    const parsed = valueJson ? JSON.parse(valueJson) : null;
    if (ok) entry.resolve(unpackValue(parsed));
    else entry.reject(new CodaSourceError((parsed && parsed.code) || 'network', parsed && parsed.message, parsed && parsed.details));
  };
  globalThis.__coda_progress__ = function (id, done, total) {
    const entry = pending.get(id);
    if (entry && entry.onProgress) { try { entry.onProgress(done, total); } catch (_) {} }
  };
  function sync(name) {
    const rawArgs = Array.prototype.slice.call(arguments, 1).map(packArg);
    const resJson = N.syncJson(name, JSON.stringify(rawArgs));
    const res = JSON.parse(resJson);
    if (!res.ok) {
      const err = res.error || {};
      throw new CodaSourceError(err.code || 'script', err.message || 'Host call failed', err.details);
    }
    return unpackValue(res.value);
  }

  // ---------- timers ----------
  const timers = new Map();
  let nextTimer = 1;
  function schedule(fn, delay, args, repeat) {
    if (typeof fn !== 'function') throw new TypeError('callback must be a function');
    const id = nextTimer++;
    timers.set(id, { fn: fn, args: args, delay: Math.max(0, Number(delay) || 0), repeat: repeat });
    sync('timer', id, Math.max(0, Number(delay) || 0));
    return id;
  }
  globalThis.__coda_timer__ = function (id) {
    const timer = timers.get(id);
    if (!timer) return;
    if (timer.repeat) sync('timer', id, Math.max(10, timer.delay)); else timers.delete(id);
    try { timer.fn.apply(undefined, timer.args); } catch (error) { sync('log', 'error', 'timer: ' + describeError(error).message); }
  };
  globalThis.setTimeout = function (fn, delay) { return schedule(fn, delay, Array.prototype.slice.call(arguments, 2), false); };
  globalThis.setInterval = function (fn, delay) { return schedule(fn, delay, Array.prototype.slice.call(arguments, 2), true); };
  globalThis.clearTimeout = globalThis.clearInterval = function (id) { timers.delete(id); };
  globalThis.queueMicrotask = function (fn) { Promise.resolve().then(fn); };

  // ---------- text, base64 ----------
  if (typeof globalThis.TextEncoder === 'undefined') {
    globalThis.TextEncoder = class TextEncoder {
      get encoding() { return 'utf-8'; }
      encode(text) { return sync('utf8.encode', String(text === undefined ? '' : text)); }
    };
  }
  if (typeof globalThis.TextDecoder === 'undefined') {
    globalThis.TextDecoder = class TextDecoder {
      constructor(label) { this.label = String(label || 'utf-8').toLowerCase(); }
      get encoding() { return this.label; }
      decode(bytes) { return bytes === undefined ? '' : sync('text.decode', bytes, this.label); }
    };
  }
  if (typeof globalThis.atob === 'undefined') {
    globalThis.atob = function (text) { return sync('atob', String(text)); };
  }
  if (typeof globalThis.btoa === 'undefined') {
    globalThis.btoa = function (text) { return sync('btoa', String(text)); };
  }

  // ---------- URL & URLSearchParams ----------
  function formEncode(text) {
    return encodeURIComponent(text).replace(/%20/g, '+').replace(/[!'()~]/g, function (c) {
      return '%' + c.charCodeAt(0).toString(16).toUpperCase();
    });
  }
  function formDecode(text) {
    try { return decodeURIComponent(text.replace(/\+/g, ' ')); } catch (_) { return text; }
  }
  if (typeof globalThis.URLSearchParams === 'undefined') {
    class URLSearchParams {
      constructor(init) {
        this._list = [];
        this._url = null;
        if (init == null) return;
        if (typeof init === 'string') this._parse(init);
        else if (Array.isArray(init)) for (const pair of init) this._list.push([String(pair[0]), String(pair[1])]);
        else for (const key of Object.keys(init)) this._list.push([key, String(init[key])]);
      }
      _parse(text) {
        this._list = [];
        const query = text.charAt(0) === '?' ? text.slice(1) : text;
        if (!query) return;
        for (const part of query.split('&')) {
          if (!part) continue;
          const idx = part.indexOf('=');
          const k = idx < 0 ? part : part.slice(0, idx);
          const v = idx < 0 ? '' : part.slice(idx + 1);
          this._list.push([formDecode(k), formDecode(v)]);
        }
      }
      append(key, value) { this._list.push([String(key), String(value)]); }
      get(key) { const p = this._list.find(function (x) { return x[0] === String(key); }); return p ? p[1] : null; }
      toString() { return this._list.map(function (p) { return formEncode(p[0]) + '=' + formEncode(p[1]); }).join('&'); }
    }
    globalThis.URLSearchParams = URLSearchParams;
  }

  // ---------- console / log ----------
  function formatLog(args) {
    return Array.prototype.map.call(args, function (item) {
      if (typeof item === 'string') return item;
      if (item instanceof Error) return item.name + ': ' + item.message;
      try { return JSON.stringify(item); } catch (_) { return String(item); }
    }).join(' ');
  }
  const log = freeze({
    debug: function () { sync('log', 'debug', formatLog(arguments)); },
    info: function () { sync('log', 'info', formatLog(arguments)); },
    warn: function () { sync('log', 'warn', formatLog(arguments)); },
    error: function () { sync('log', 'error', formatLog(arguments)); },
  });
  globalThis.console = freeze({ log: log.info, info: log.info, debug: log.debug, warn: log.warn, error: log.error, trace: log.debug });

  // ---------- coda.codec ----------
  const fastTextEncoder = typeof globalThis.TextEncoder === 'function' ? new globalThis.TextEncoder() : null;
  const fastUtf8Decoder = typeof globalThis.TextDecoder === 'function' ? new globalThis.TextDecoder('utf-8') : null;
  const codec = freeze({
    utf8: freeze({
      encode: function (text) {
        const s = String(text);
        return fastTextEncoder ? fastTextEncoder.encode(s) : sync('utf8.encode', s);
      },
      decode: function (bytes) {
        if (fastUtf8Decoder) {
          try { return fastUtf8Decoder.decode(bytes); } catch (_) {}
        }
        return sync('text.decode', bytes, 'utf-8');
      },
    }),
    base64: freeze({
      encode: function (bytes, options) {
        if (bytes instanceof Uint8Array) {
          const encoded = bytesToB64(bytes);
          return options && options.url ? encoded.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '') : encoded;
        }
        return sync('base64.encode', bytes, !!(options && options.url));
      },
      decode: function (text) { return b64ToBytes(String(text)); },
    }),
    hex: freeze({
      encode: function (bytes) { return sync('hex.encode', bytes); },
      decode: function (text) { return sync('hex.decode', String(text)); },
    }),
    latin1: freeze({
      encode: function (text) { return sync('latin1.encode', String(text)); },
      decode: function (bytes) { return sync('text.decode', bytes, 'latin1'); },
    }),
    zlib: freeze({
      inflate: function (bytes, format) { return sync('zlib.inflate', bytes, format || 'zlib'); },
      deflate: function (bytes, format) { return sync('zlib.deflate', bytes, format || 'zlib'); },
    }),
    gzip: freeze({
      decompress: function (bytes) { return sync('zlib.inflate', bytes, 'gzip'); },
      compress: function (bytes) { return sync('zlib.deflate', bytes, 'gzip'); },
    }),
    concat: function () { return sync('bytes.concat', Array.prototype.slice.call(arguments)); },
  });

  // ---------- coda.crypto ----------
  function output(bytes, encoding) {
    switch (encoding) {
      case 'hex': return sync('hex.encode', bytes);
      case 'base64': return sync('base64.encode', bytes, false);
      case 'utf8': return sync('text.decode', bytes, 'utf-8');
      default: return bytes;
    }
  }
  function makeHash(algorithm) {
    return function (data, encoding) { return output(sync('hash', algorithm, data), encoding || 'hex'); };
  }
  function makeCipher(algorithm, encrypt) {
    return function (data, key, options) {
      options = options || {};
      const bytes = sync('cipher', {
        algorithm: algorithm,
        mode: options.mode || 'cbc',
        encrypt: encrypt,
        data: packArg(data),
        key: packArg(key),
        iv: options.iv === undefined ? null : packArg(options.iv),
        padding: options.padding !== false && options.padding !== 'none',
        aad: options.aad === undefined ? null : packArg(options.aad),
        tag: options.tag === undefined ? null : packArg(options.tag),
      });
      return output(bytes, options.output || 'bytes');
    };
  }
  const crypto = freeze({
    md5: makeHash('md5'), sha1: makeHash('sha1'), sha256: makeHash('sha256'), sha512: makeHash('sha512'),
    hash: function (algorithm, data, encoding) { return output(sync('hash', algorithm, data), encoding || 'hex'); },
    hmac: function (algorithm, key, data, encoding) { return output(sync('hmac', algorithm, key, data), encoding || 'hex'); },
    aes: freeze({ encrypt: makeCipher('aes', true), decrypt: makeCipher('aes', false) }),
    des: freeze({ encrypt: makeCipher('des', true), decrypt: makeCipher('des', false) }),
    tripleDes: freeze({ encrypt: makeCipher('3des', true), decrypt: makeCipher('3des', false) }),
    rsa: freeze({
      encrypt: function (data, publicKey, options) {
        options = options || {};
        return output(sync('rsa', data, String(publicKey), options.padding || 'pkcs1'), options.output || 'bytes');
      },
    }),
    randomBytes: function (count) { return sync('random', Number(count) || 0); },
    uuid: function () { return sync('uuid'); },
  });

  // ---------- coda.decrypt ----------
  const decrypt = freeze({
    schemes: function () { return sync('decrypt.schemes'); },
    lyrics: function (scheme, payload) { return sync('decrypt.lyrics', String(scheme), String(payload)); },
    lrcxTiming: function (text) {
      const factors = sync('decrypt.lrcxFactors', String(text));
      return function (a, b) { return sync('decrypt.lrcxTiming', Number(a), Number(b), factors); };
    },
  });

  // ---------- coda.net ----------
  function headersObject(init) {
    const result = {};
    if (!init) return result;
    if (typeof init.forEach === 'function' && !Array.isArray(init)) {
      init.forEach(function (value, key) { result[String(key)] = String(value); });
    } else if (Array.isArray(init)) {
      for (const pair of init) result[String(pair[0])] = String(pair[1]);
    } else {
      for (const key of Object.keys(init)) if (init[key] != null) result[key] = String(init[key]);
    }
    return result;
  }
  class Headers {
    constructor(raw, setCookies) { this._raw = raw || {}; this._cookies = setCookies || []; }
    get(name) { const v = this._raw[String(name).toLowerCase()]; return v === undefined ? null : v; }
    has(name) { return Object.prototype.hasOwnProperty.call(this._raw, String(name).toLowerCase()); }
    getSetCookie() { return this._cookies.slice(); }
    forEach(fn, self) { for (const k of Object.keys(this._raw)) fn.call(self, this._raw[k], k, this); }
    entries() { return Object.entries(this._raw)[Symbol.iterator](); }
    keys() { return Object.keys(this._raw)[Symbol.iterator](); }
    [Symbol.iterator]() { return this.entries(); }
    toJSON() { return Object.assign({}, this._raw); }
  }
  class Response {
    constructor(raw) {
      this.status = raw.status;
      this.statusText = raw.statusText || '';
      this.url = raw.url || '';
      this.ok = raw.status >= 200 && raw.status < 300;
      this.redirected = !!raw.redirected;
      this.headers = new Headers(raw.headers, raw.setCookies);
      this._text = typeof raw.bodyText === 'string' ? raw.bodyText : null;
      this._bodyBase64 = typeof raw.bodyBase64 === 'string' ? raw.bodyBase64 : '';
      this._body = null;
    }
    _ensureBytes() {
      if (this._body !== null) return this._body;
      if (this._bodyBase64.length > 0) {
        this._body = b64ToBytes(this._bodyBase64);
        this._bodyBase64 = '';
      } else if (this._text !== null) {
        this._body = fastTextEncoder ? fastTextEncoder.encode(this._text) : sync('utf8.encode', this._text);
      } else {
        this._body = new Uint8Array(0);
      }
      return this._body;
    }
    bytes() { return Promise.resolve(this._ensureBytes()); }
    arrayBuffer() {
      const b = this._ensureBytes();
      return Promise.resolve(b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength));
    }
    text() {
      const type = this.headers.get('content-type') || '';
      const match = /charset=([^;]+)/i.exec(type);
      const charset = match ? match[1].trim().replace(/['"]/g, '').toLowerCase() : '';
      if (this._text !== null && (charset === '' || charset === 'utf-8' || charset === 'utf8' || charset === 'us-ascii' || charset === 'ascii')) {
        return Promise.resolve(this._text);
      }
      const bytes = this._ensureBytes();
      if (typeof globalThis.TextDecoder === 'function') {
        try {
          return Promise.resolve(new globalThis.TextDecoder(charset || 'utf-8').decode(bytes));
        } catch (_) {}
      }
      return Promise.resolve(sync('text.decode', bytes, charset || 'utf-8'));
    }
    json() { return this.text().then(function (t) { return JSON.parse(t); }); }
  }
  function requestBody(init) {
    if (init.json !== undefined) return { body: JSON.stringify(init.json), type: 'application/json' };
    if (init.form !== undefined) {
      const params = init.form instanceof URLSearchParams ? init.form : new URLSearchParams(init.form);
      return { body: params.toString(), type: 'application/x-www-form-urlencoded' };
    }
    if (init.body instanceof URLSearchParams) return { body: init.body.toString(), type: 'application/x-www-form-urlencoded;charset=UTF-8' };
    if (init.body && init.body.__codaMultipart) return { body: init.body.body, type: init.body.contentType };
    return { body: init.body === undefined ? null : init.body, type: null };
  }
  function fetch(input, init) {
    init = init || {};
    const url = String(input && input.href ? input.href : input);
    const headers = headersObject(init.headers);
    const body = requestBody(init);
    if (body.type && !Object.keys(headers).some(function (k) { return k.toLowerCase() === 'content-type'; })) {
      headers['Content-Type'] = body.type;
    }
    let query = '';
    if (init.query) {
      const params = init.query instanceof URLSearchParams ? init.query : new URLSearchParams(init.query);
      query = params.toString();
    }
    const finalUrl = query ? url + (url.indexOf('?') < 0 ? '?' : '&') + query : url;
    return host('net.fetch', [{
      url: finalUrl,
      method: String(init.method || (body.body != null ? 'POST' : 'GET')).toUpperCase(),
      headers: headers,
      timeout: init.timeout || 0,
      redirect: init.redirect || 'follow',
      cookies: init.cookies !== false,
      userAgent: init.userAgent || null,
    }, body.body]).then(function (raw) { return new Response(raw); });
  }
  const cookies = freeze({
    list: function (domain) { return sync('cookies.list', domain == null ? null : String(domain)); },
    get: function (name, domain) {
      const found = sync('cookies.list', domain == null ? null : String(domain)).find(function (c) { return c.name === name; });
      return found ? found.value : null;
    },
    set: function (cookie) { sync('cookies.set', cookie); },
    remove: function (name, domain) { sync('cookies.remove', name == null ? null : String(name), domain == null ? null : String(domain)); },
    clear: function () { sync('cookies.remove', null, null); },
  });
  function toBytes(value) {
    if (value == null) return new Uint8Array(0);
    if (value instanceof Uint8Array) return value;
    if (ArrayBuffer.isView(value)) return new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
    if (value instanceof ArrayBuffer) return new Uint8Array(value);
    if (Array.isArray(value)) return new Uint8Array(value.map(function (n) { return Number(n) & 0xff; }));
    return sync('utf8.encode', String(value));
  }
  function buildMultipart(fields) {
    if (!Array.isArray(fields)) throw new TypeError('multipart fields must be an array');
    const boundary = '----CodaBoundary' + sync('hex.encode', sync('random', 12));
    const parts = [];
    for (let i = 0; i < fields.length; i++) {
      const f = fields[i] || {};
      const name = String(f.name || '').replace(/"/g, '%22');
      let head = '--' + boundary + '\r\nContent-Disposition: form-data; name="' + name + '"';
      if (f.filename != null) {
        head += '; filename="' + String(f.filename).replace(/"/g, '%22') + '"';
      }
      head += '\r\n';
      if (f.contentType != null) {
        head += 'Content-Type: ' + String(f.contentType) + '\r\n';
      } else if (f.filename != null) {
        head += 'Content-Type: application/octet-stream\r\n';
      }
      head += '\r\n';
      parts.push(sync('utf8.encode', head));
      parts.push(toBytes(f.value));
      parts.push(sync('utf8.encode', '\r\n'));
    }
    parts.push(sync('utf8.encode', '--' + boundary + '--\r\n'));
    return freeze({
      __codaMultipart: true,
      contentType: 'multipart/form-data; boundary=' + boundary,
      body: sync('bytes.concat', parts),
    });
  }
  function upload(url, options) {
    options = options || {};
    const req = {
      url: String(url),
      file: String(options.file || ''),
      method: String(options.method || 'POST').toUpperCase(),
      headers: headersObject(options.headers),
      offset: options.offset == null ? 0 : Number(options.offset),
      length: options.length == null ? -1 : Number(options.length),
      timeout: options.timeout || 0,
      cookies: options.cookies !== false,
    };
    return host('net.upload', [req], options.onProgress).then(function (raw) {
      return new Response(raw);
    });
  }
  const net = freeze({
    fetch: fetch,
    cookies: cookies,
    multipart: buildMultipart,
    upload: upload,
  });
  globalThis.fetch = fetch;
  globalThis.Headers = Headers;

  // ---------- storage, secrets, files, ui, device, i18n ----------
  const storage = freeze({
    get: function (key, fallback) {
      const value = sync('storage.get', String(key));
      return value === undefined || value === null ? (fallback === undefined ? null : fallback) : value;
    },
    set: function (key, value) { sync('storage.set', String(key), value === undefined ? null : JSON.stringify(value)); },
    remove: function (key) { sync('storage.set', String(key), null); },
    keys: function () { return sync('storage.keys'); },
  });
  const secrets = freeze({
    get: function (slot) { return sync('secrets.get', String(slot)); },
    set: function (slot, value) { sync('secrets.set', String(slot), value == null ? null : String(value)); },
    remove: function (slot) { sync('secrets.set', String(slot), null); },
    legacy: function () { return null; },
  });
  const files = freeze({
    pick: function (options) {
      const types = options && Array.isArray(options.types) ? options.types.map(String) : [];
      return host('files.pick', [types]);
    },
    describe: function (handle) {
      return host('files.describe', [String(handle)]);
    },
    read: function (handle, offset, length) {
      return host('files.read', [String(handle), offset == null ? 0 : Number(offset), length == null ? -1 : Number(length)]);
    },
  });
  const ui = freeze({
    openWebSession: function (options) { return host('ui.webSession', [options || {}]); },
    openPage: function (options) {
      return host('ui.openPage', [options || {}]).then(function (id) {
        return freeze({
          load: function () { return host('page.load', [id]); },
          evaluate: function (script, args) { return host('page.evaluate', [id, String(script), args === undefined ? {} : safeJSON(args)]); },
          runScript: function (path) { return host('page.runScript', [id, String(path)]); },
          cookies: function () { return host('page.cookies', [id]); },
          show: function (opts) { return host('page.show', [id, opts && opts.title ? String(opts.title) : null]); },
          hide: function () { return host('page.hide', [id]); },
          close: function () { return host('page.close', [id]).catch(function () {}); },
        });
      });
    },
    openExternal: function (url) { return host('ui.openExternal', [String(url)]); },
    toast: function (text) { sync('ui.toast', String(text)); },
  });
  const device = freeze(setup.device || { platform: 'harmonyos', osVersion: '5.0', appVersion: '0.1.0', language: 'zh-Hans', deviceId: 'default' });
  const locales = setup.locales || {};
  const tables = (function () {
    const lang = String(setup.language || 'zh-Hans');
    const parts = lang.split('-');
    const names = parts.map(function (_, i) { return parts.slice(0, parts.length - i).join('-'); });
    const related = Object.keys(locales).sort().filter(function (name) { return name.startsWith(parts[0] + '-'); });
    return names.concat(related, 'en').map(function (name) { return locales[name]; }).filter(Boolean);
  })();
  const i18n = freeze({
    language: function () { return String(setup.language || 'zh-Hans'); },
    text: function (key, values) {
      let text;
      for (const table of tables) {
        if (table[key] !== undefined) { text = table[key]; break; }
      }
      if (text === undefined) text = String(key);
      if (values) {
        text = text.replace(/\{(\w+)\}/g, function (all, name) {
          return values[name] === undefined ? all : String(values[name]);
        });
      }
      return text;
    },
  });

  // ---------- coda.sources ----------
  const declared = setup.sources || {};
  const registered = new Map();
  function describeSource(def) {
    const capabilities = {};
    const caps = def.capabilities || {};
    for (const id of Object.keys(caps)) {
      const cap = caps[id];
      if (!cap || typeof cap !== 'object') continue;
      const members = [];
      const values = {};
      const seen = new Set();
      let proto = cap;
      while (proto && proto !== Object.prototype) {
        for (const name of Object.getOwnPropertyNames(proto)) {
          if (seen.has(name) || name === 'constructor') continue;
          seen.add(name);
          const value = cap[name];
          if (typeof value === 'function') members.push(name);
          else if (value !== undefined) values[name] = safeJSON(value);
        }
        proto = Object.getPrototypeOf(proto);
      }
      capabilities[id] = { members: members, values: values };
    }
    return {
      capabilities: capabilities,
      hasAvailability: typeof def.getAvailability === 'function',
      hasDescribeFailure: typeof def.describeFailure === 'function',
    };
  }
  const sources = freeze({
    error: function (code, message, details) { return new CodaSourceError(code, message, details); },
    register: function (def) {
      if (!def || typeof def !== 'object') throw new TypeError('register needs a source definition');
      const id = String(def.id);
      const manifest = declared[id];
      if (!manifest) throw new CodaSourceError('invalid-source', 'Source ' + id + ' is not declared in plugin.json');
      if (registered.has(id)) throw new CodaSourceError('invalid-source', 'Source ' + id + ' is already registered');
      const caps = def.capabilities || {};
      const ids = Object.keys(caps);
      if (!ids.length) throw new CodaSourceError('invalid-source', 'Source ' + id + ' has no capabilities');
      for (const cap of ids) {
        if (cap.indexOf('x.') === 0) continue;
        if (manifest.requires.indexOf(cap) < 0) {
          throw new CodaSourceError('invalid-source', 'Capability ' + cap + ' is not listed in requires');
        }
      }
      registered.set(id, def);
      sync('sources.register', id, describeSource(def));
      return freeze({
        id: id,
        changed: function () { sync('sources.register', id, describeSource(def)); },
      });
    },
  });

  // ---------- host -> plugin ----------
  function settleCall(id, promise) {
    Promise.resolve(promise).then(function (value) {
      let json;
      try { json = value === undefined ? 'null' : JSON.stringify(value); } catch (error) {
        N.settleJson(id, false, JSON.stringify(describeError(new CodaSourceError('script', 'Result is not JSON: ' + error.message))));
        return;
      }
      N.settleJson(id, true, json === undefined ? 'null' : json);
    }, function (error) {
      N.settleJson(id, false, JSON.stringify(describeError(error)));
    });
  }
  globalThis.__coda_invoke__ = function (id, sourceID, capability, member, argsJSON) {
    let result;
    try {
      const def = registered.get(sourceID);
      if (!def) throw new CodaSourceError('not-registered', 'Source ' + sourceID + ' is not registered');
      let target;
      let fn;
      if (capability === '') {
        target = def;
        fn = def[member];
      } else {
        target = (def.capabilities || {})[capability];
        if (!target) throw new CodaSourceError('unsupported', 'Capability ' + capability + ' is not registered');
        fn = target[member];
      }
      if (typeof fn !== 'function') throw new CodaSourceError('unsupported', capability + '.' + member + ' is not a function');
      result = fn.apply(target, JSON.parse(argsJSON || '[]'));
    } catch (error) {
      result = Promise.reject(error);
    }
    settleCall(id, result);
  };

  let dispose = null;
  globalThis.__coda_activate__ = function (id) {
    let result;
    try {
      const mod = globalThis.__coda_module__ || {};
      const activate = (mod.exports && (mod.exports.activate || (mod.exports.default && mod.exports.default.activate))) || globalThis.activate;
      if (typeof activate !== 'function') throw new CodaSourceError('script', 'Plugin does not export activate(coda)');
      result = Promise.resolve(activate(coda)).then(function (value) {
        if (typeof value === 'function') dispose = value;
        return null;
      });
    } catch (error) {
      result = Promise.reject(error);
    }
    settleCall(id, result);
  };
  globalThis.__coda_deactivate__ = function () {
    if (typeof dispose === 'function') { try { dispose(); } catch (_) {} }
    dispose = null;
    timers.clear();
  };

  const coda = freeze({
    version: setup.hostVersion || '0.1.0',
    plugin: freeze({ id: setup.pluginID || '', version: setup.pluginVersion || '0.0.0' }),
    sources: sources, net: net, crypto: crypto, codec: codec, decrypt: decrypt,
    storage: storage, secrets: secrets, files: files, ui: ui, device: device, i18n: i18n, log: log,
  });
  globalThis.module = { exports: {} };
  globalThis.exports = globalThis.module.exports;
  globalThis.__coda_module__ = globalThis.module;
})();
