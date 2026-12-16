// Runs a scraper-list scraper (CommonJS, getStreams(tmdbId, mediaType, season, episode)) as a
// VyseTV plugin. Needs vega_runtime.js and __cryptoLib defined first.
var __scrapers = (function () {
  var modules = {
    'cheerio': __cheerioLib,
    'cheerio-without-node-native': __cheerioLib,
    'react-native-cheerio': __cheerioLib,
    'axios': __axiosLib,
    'crypto-js': __cryptoLib
  };
  function require(name) {
    if (Object.prototype.hasOwnProperty.call(modules, name)) return modules[name];
    throw new Error("Cannot find module '" + name + "'");
  }
  if (typeof globalThis.global === 'undefined') globalThis.global = globalThis;
  if (typeof globalThis.window === 'undefined') globalThis.window = globalThis;
  if (typeof globalThis.self === 'undefined') globalThis.self = globalThis;
  if (typeof globalThis.CryptoJS === 'undefined') globalThis.CryptoJS = __cryptoLib;
  if (typeof console.debug !== 'function') console.debug = console.log;

  var found = null, catalogFn = null, metaFn = null;
  function text(x) { return x == null ? '' : String(x).trim(); }
  function own(ex, name, before) {
    if (ex && typeof ex[name] === 'function') return ex[name];
    return globalThis[name] !== before && typeof globalThis[name] === 'function' ? globalThis[name] : null;
  }

  return {
    // The scraper's code runs in a function of its own, so its getStreams stays its own.
    load: function (id, run) {
      globalThis.SCRAPER_ID = id;
      globalThis.SCRAPER_SETTINGS = {};
      var module = { exports: {} };
      var before = { getStreams: globalThis.getStreams, getCatalog: globalThis.getCatalog, getMeta: globalThis.getMeta };
      run.call(globalThis, module, module.exports, require);
      var ex = module.exports;
      found = (ex && typeof ex.getStreams === 'function' && ex.getStreams) || (typeof ex === 'function' ? ex : null) || own(null, 'getStreams', before.getStreams);
      catalogFn = own(ex, 'getCatalog', before.getCatalog);
      metaFn = own(ex, 'getMeta', before.getMeta);
    },
    getStreams: async function (q) {
      if (!found) throw new Error('the scraper has no getStreams');
      var id = q.ownId != null ? String(q.ownId) : (q.tmdbId == null ? null : String(q.tmdbId));
      if (id == null) return [];
      var tv = !!q.isTv;
      var r = await found(id, tv ? 'tv' : 'movie', tv ? q.season : undefined, tv ? q.episode : undefined, q);
      return (Array.isArray(r) ? r : []).filter(function (s) { return s && typeof s.url === 'string'; }).map(function (s) {
        var hints = s.behaviorHints || {};
        var proxy = hints.proxyHeaders && hints.proxyHeaders.request;
        var label = [text(s.title), text(s.size)].filter(Boolean).join(' · ');
        var subs = Array.isArray(s.subtitles)
          ? s.subtitles.filter(function (x) { return x && typeof x.url === 'string'; }).map(function (x) {
              return {
                url: x.url,
                lang: text(x.lang || x.srclang || x.language) || undefined,
                format: text(x.format || x.type) || undefined,
                label: text(x.label || x.name) || undefined,
                headers: x.headers || undefined
              };
            })
          : undefined;
        var quals = Array.isArray(s.qualities)
          ? s.qualities.filter(function (x) { return x && typeof x.url === 'string'; }).map(function (x) {
              return {
                url: x.url,
                label: text(x.label || x.quality) || undefined
              };
            })
          : undefined;
        return {
          url: s.url,
          type: typeof s.type === 'string' ? s.type : undefined,
          quality: text(s.quality) || undefined,
          server: text(s.name) || text(s.provider) || undefined,
          label: label || undefined,
          audio: text(s.audio) || undefined,
          headers: s.headers || proxy || undefined,
          qualities: quals && quals.length > 1 ? quals : undefined,
          subtitles: subs && subs.length ? subs : undefined,
          thumbsVtt: text(s.thumbsVtt) || undefined
        };
      });
    },
    // Asked both ways scripts are written: Stremio's and the paged one.
    catalog: async function (q) {
      if (!catalogFn) throw new Error('the scraper has no getCatalog');
      var extra = {};
      if (q.search) extra.search = q.search;
      if (q.skip) extra.skip = q.skip;
      if (q.genre) extra.genre = q.genre;
      var r = await catalogFn({
        catalogId: q.catalogId, id: q.catalogId, type: q.type, pageToken: q.pageToken || undefined, page: q.page || 1,
        skip: q.skip || 0, search: q.search || undefined, query: q.search || undefined, genre: q.genre || undefined, extra: extra
      });
      var list = Array.isArray(r) ? r : (r && (r.metas || r.items || r.results)) || [];
      return {
        metas: (Array.isArray(list) ? list : []).filter(function (m) { return m && m.id != null && (m.name || m.title); }),
        next: r && !Array.isArray(r) && r.nextPageToken != null ? String(r.nextPageToken) : undefined
      };
    },
    meta: async function (q) {
      if (!metaFn) return { meta: null };
      var r = await metaFn({ id: q.id, type: q.type });
      var m = r && (r.meta || (r.id != null ? r : null));
      return { meta: m || null };
    }
  };
})();
globalThis.__scraperCatalog = function (q) { return __scrapers.catalog(q); };
globalThis.__scraperMeta = function (q) { return __scrapers.meta(q); };
