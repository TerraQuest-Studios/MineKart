// Luanti needs threads, and browsers only allow those on pages sent with the two headers below.
// GitHub Pages cannot send them, so this adds them to everything in this folder.

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

self.addEventListener("fetch", (event) => {
    const request = event.request;
    if (new URL(request.url).origin !== self.location.origin) return;
    // Browsers refuse to fetch these from a service worker
    if (request.cache === "only-if-cached" && request.mode !== "same-origin") return;

    event.respondWith(fetch(request).then((response) => {
        if (response.status === 0) return response; // redirects, which cannot be changed
        const headers = new Headers(response.headers);
        headers.set("Cross-Origin-Embedder-Policy", "require-corp");
        headers.set("Cross-Origin-Opener-Policy", "same-origin");
        // These cannot have a body, not even an empty one
        const body = [204, 205, 304].includes(response.status) ? null : response.body;
        return new Response(body, {
            status: response.status,
            statusText: response.statusText,
            headers,
        });
    }));
});
