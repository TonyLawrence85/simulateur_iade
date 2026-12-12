// Service worker minimal (Lot 4 — installabilité PWA).
//
// Ne met en cache QUE les assets statiques fingerprintés (/assets/...) : leur nom de fichier
// change à chaque déploiement, donc le cache ne peut jamais servir une version périmée. Tout le
// reste (pages HTML, requêtes de simulation) passe toujours par le réseau — volontairement, pour
// ne jamais risquer de servir une page authentifiée ou un token CSRF périmé depuis le cache.
const ASSET_CACHE = "vps-assets-v1"

self.addEventListener("install", (event) => {
  self.skipWaiting()
})

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== ASSET_CACHE).map((k) => caches.delete(k)))
    )
  )
})

self.addEventListener("fetch", (event) => {
  const { request } = event
  if (request.method !== "GET" || !request.url.includes("/assets/")) return

  event.respondWith(
    caches.open(ASSET_CACHE).then(async (cache) => {
      const cached = await cache.match(request)
      if (cached) return cached

      const response = await fetch(request)
      if (response.ok) cache.put(request, response.clone())
      return response
    })
  )
})
