(function (g) {
  'use strict';

  if (typeof g.globalThis === 'undefined') { g.globalThis = g; }
  if (typeof g.window === 'undefined') { g.window = g; }
  if (typeof g.self === 'undefined') { g.self = g; }

  // Base64 helpers (btoa / atob)
  var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  if (typeof g.btoa !== 'function') {
    g.btoa = function (input) {
      var str = String(input);
      var output = '';
      for (var i = 0; i < str.length; i += 3) {
        var c1 = str.charCodeAt(i) & 0xFF;
        var hasC2 = (i + 1) < str.length;
        var hasC3 = (i + 2) < str.length;
        var c2 = hasC2 ? (str.charCodeAt(i + 1) & 0xFF) : 0;
        var c3 = hasC3 ? (str.charCodeAt(i + 2) & 0xFF) : 0;
        var n = (c1 << 16) | (c2 << 8) | c3;
        output += B64[(n >> 18) & 63];
        output += B64[(n >> 12) & 63];
        output += hasC2 ? B64[(n >> 6) & 63] : '=';
        output += hasC3 ? B64[n & 63] : '=';
      }
      return output;
    };
  }
  if (typeof g.atob !== 'function') {
    var B64_MAP = {};
    for (var k = 0; k < B64.length; k++) { B64_MAP[B64.charAt(k)] = k; }
    g.atob = function (input) {
      var str = String(input).replace(/[\t\n\f\r ]+/g, '').replace(/-/g, '+').replace(/_/g, '/');
      str = str.replace(/=+$/, '');
      var out = '';
      for (var i = 0; i < str.length; i += 4) {
        var a = B64_MAP[str.charAt(i)] || 0;
        var b = B64_MAP[str.charAt(i + 1)] || 0;
        var hasC = (i + 2) < str.length;
        var hasD = (i + 3) < str.length;
        var c = hasC ? (B64_MAP[str.charAt(i + 2)] || 0) : 0;
        var d = hasD ? (B64_MAP[str.charAt(i + 3)] || 0) : 0;
        var n = (a << 18) | (b << 12) | (c << 6) | d;
        out += String.fromCharCode((n >> 16) & 0xFF);
        if (hasC) out += String.fromCharCode((n >> 8) & 0xFF);
        if (hasD) out += String.fromCharCode(n & 0xFF);
      }
      return out;
    };
  }

  // TextEncoder / TextDecoder (UTF-8)
  if (typeof g.TextEncoder !== 'function') {
    g.TextEncoder = function () {};
    g.TextEncoder.prototype.encode = function (text) {
      var str = String(text == null ? '' : text);
      var bytes = [];
      for (var i = 0; i < str.length; i++) {
        var code = str.charCodeAt(i);
        if (code >= 0xD800 && code < 0xDC00 && i + 1 < str.length) {
          var next = str.charCodeAt(i + 1);
          if (next >= 0xDC00 && next < 0xE000) {
            code = 0x10000 + ((code - 0xD800) << 10) + (next - 0xDC00);
            i++;
          }
        }
        if (code < 0x80) bytes.push(code);
        else if (code < 0x800) bytes.push(0xC0 | (code >> 6), 0x80 | (code & 63));
        else if (code < 0x10000) bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 63), 0x80 | (code & 63));
        else bytes.push(0xF0 | (code >> 18), 0x80 | ((code >> 12) & 63), 0x80 | ((code >> 6) & 63), 0x80 | (code & 63));
      }
      return new Uint8Array(bytes);
    };
  }
  if (typeof g.TextDecoder !== 'function') {
    g.TextDecoder = function (label) {
      this.encoding = String(label || 'utf-8').toLowerCase();
    };
    g.TextDecoder.prototype.decode = function (input) {
      if (!input) return '';
      var bytes = input instanceof Uint8Array ? input : new Uint8Array(input.buffer || input);
      if (this.encoding === 'latin1' || this.encoding === 'iso-8859-1') {
        var l = '';
        for (var j = 0; j < bytes.length; j++) l += String.fromCharCode(bytes[j]);
        return l;
      }
      var out = '';
      for (var i = 0; i < bytes.length;) {
        var b = bytes[i];
        var code;
        if (b < 0x80) { code = b; i += 1; }
        else if ((b & 0xE0) === 0xC0) { code = ((b & 31) << 6) | (bytes[i + 1] & 63); i += 2; }
        else if ((b & 0xF0) === 0xE0) { code = ((b & 15) << 12) | ((bytes[i + 1] & 63) << 6) | (bytes[i + 2] & 63); i += 3; }
        else if ((b & 0xF8) === 0xF0) { code = ((b & 7) << 18) | ((bytes[i + 1] & 63) << 12) | ((bytes[i + 2] & 63) << 6) | (bytes[i + 3] & 63); i += 4; }
        else { code = 0xFFFD; i += 1; }
        if (code <= 0xFFFF) {
          out += String.fromCharCode(code);
        } else {
          code -= 0x10000;
          out += String.fromCharCode(0xD800 + (code >> 10), 0xDC00 + (code & 0x3FF));
        }
      }
      return out;
    };
  }

  // URLSearchParams
  if (typeof g.URLSearchParams !== 'function') {
    function URLSearchParams(init) {
      this._entries = [];
      if (typeof init === 'string') {
        var s = init.charAt(0) === '?' ? init.slice(1) : init;
        if (s) {
          var parts = s.split('&');
          for (var i = 0; i < parts.length; i++) {
            var p = parts[i];
            if (!p) continue;
            var eq = p.indexOf('=');
            var k = eq >= 0 ? p.slice(0, eq) : p;
            var v = eq >= 0 ? p.slice(eq + 1) : '';
            this._entries.push([decodeURIComponent(k.replace(/\+/g, ' ')), decodeURIComponent(v.replace(/\+/g, ' '))]);
          }
        }
      } else if (init && typeof init === 'object') {
        var keys = Object.keys(init);
        for (var j = 0; j < keys.length; j++) {
          this._entries.push([keys[j], String(init[keys[j]])]);
        }
      }
    }
    URLSearchParams.prototype.append = function (k, v) { this._entries.push([String(k), String(v)]); };
    URLSearchParams.prototype.set = function (k, v) {
      var ks = String(k);
      var replaced = false;
      var next = [];
      for (var i = 0; i < this._entries.length; i++) {
        if (this._entries[i][0] === ks) {
          if (!replaced) { next.push([ks, String(v)]); replaced = true; }
        } else { next.push(this._entries[i]); }
      }
      if (!replaced) next.push([ks, String(v)]);
      this._entries = next;
    };
    URLSearchParams.prototype.get = function (k) {
      var ks = String(k);
      for (var i = 0; i < this._entries.length; i++) {
        if (this._entries[i][0] === ks) return this._entries[i][1];
      }
      return null;
    };
    URLSearchParams.prototype.has = function (k) { return this.get(k) !== null; };
    URLSearchParams.prototype.delete = function (k) {
      var ks = String(k);
      this._entries = this._entries.filter(function (pair) { return pair[0] !== ks; });
    };
    URLSearchParams.prototype.forEach = function (fn, thisArg) {
      for (var i = 0; i < this._entries.length; i++) {
        fn.call(thisArg, this._entries[i][1], this._entries[i][0], this);
      }
    };
    URLSearchParams.prototype.toString = function () {
      return this._entries.map(function (p) {
        return encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1]);
      }).join('&');
    };
    g.URLSearchParams = URLSearchParams;
  }

  // URL
  if (typeof g.URL !== 'function') {
    function SimpleURL(rawUrl, base) {
      var str = String(rawUrl || '');
      if (base && !/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(str)) {
        var bStr = String(base);
        var bm = bStr.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^\/?#]+)(\/[^?#]*)?/);
        if (bm) {
          if (str.charAt(0) === '/') str = bm[1] + str;
          else {
            var bp = bm[2] || '/';
            str = bm[1] + bp.slice(0, bp.lastIndexOf('/') + 1) + str;
          }
        }
      }
      var m = str.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^\/?#]+)([^?#]*)(\?[^#]*)?(#.*)?$/);
      if (!m) throw new TypeError('Invalid URL: ' + str);
      this.protocol = m[1].toLowerCase();
      this.host = m[2];
      var colon = this.host.lastIndexOf(':');
      this.hostname = colon >= 0 ? this.host.slice(0, colon) : this.host;
      this.port = colon >= 0 ? this.host.slice(colon + 1) : '';
      this.origin = this.protocol + '//' + this.host;
      this.pathname = m[3] || '/';
      this.search = m[4] || '';
      this.hash = m[5] || '';
      this.searchParams = new g.URLSearchParams(this.search);
      this.href = this.origin + this.pathname + this.search + this.hash;
    }
    SimpleURL.prototype.toString = function () {
      var q = this.searchParams.toString();
      var s = q ? ('?' + q) : '';
      return this.origin + this.pathname + s + this.hash;
    };
    g.URL = SimpleURL;
  }

  // crypto.getRandomValues
  if (typeof g.crypto !== 'object' || g.crypto === null) {
    g.crypto = {};
  }
  if (typeof g.crypto.getRandomValues !== 'function') {
    g.crypto.getRandomValues = function (typedArray) {
      if (!typedArray || typeof typedArray.length !== 'number') return typedArray;
      if (typeof g.__mune_random_bytes__ === 'function') {
        var b64 = g.__mune_random_bytes__(typedArray.byteLength || typedArray.length);
        var bin = g.atob(b64);
        var bytes = new Uint8Array(typedArray.buffer, typedArray.byteOffset, typedArray.byteLength);
        for (var i = 0; i < bytes.length && i < bin.length; i++) {
          bytes[i] = bin.charCodeAt(i);
        }
      } else {
        for (var j = 0; j < typedArray.length; j++) {
          typedArray[j] = Math.floor(Math.random() * 256);
        }
      }
      return typedArray;
    };
  }

  // console forwarding
  if (typeof g.console !== 'object' || g.console === null) {
    g.console = {};
  }
  ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
    if (typeof g.console[level] !== 'function') {
      g.console[level] = function () {
        if (typeof g.__mune_console__ === 'function') {
          var parts = [];
          for (var i = 0; i < arguments.length; i++) {
            var a = arguments[i];
            if (typeof a === 'object') {
              try { parts.push(JSON.stringify(a)); } catch (_) { parts.push(String(a)); }
            } else {
              parts.push(String(a));
            }
          }
          g.__mune_console__(level, parts.join(' '));
        }
      };
    }
  });
})(this);
