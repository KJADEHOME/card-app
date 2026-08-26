const CACHE_NAME = 'cardrealm-v2';
const STATIC_ASSETS = [
    '/',
    '/index.html',
    '/login.html',
    '/t1-launch.html',
    '/assets/t1/homeground-2026.png',
    '/assets/t1/dual-dynasty-2026.png'
];

// 安装时缓存静态资源
self.addEventListener('install', (e) => {
    e.waitUntil(
        caches.open(CACHE_NAME).then((cache) => {
            return cache.addAll(STATIC_ASSETS);
        })
    );
    self.skipWaiting();
});

// 激活时清理旧缓存
self.addEventListener('activate', (e) => {
    e.waitUntil(
        caches.keys().then((cacheNames) => {
            return Promise.all(
                cacheNames
                    .filter((name) => name !== CACHE_NAME)
                    .map((name) => caches.delete(name))
            );
        })
    );
    self.clients.claim();
});

// 网络优先，离线用缓存
self.addEventListener('fetch', (e) => {
    const requestUrl = new URL(e.request.url);

    // 只处理同源 GET 静态请求。支付/API POST、Supabase 和第三方资源全部直连网络。
    if (e.request.method !== 'GET' || requestUrl.origin !== self.location.origin) {
        return;
    }
    
    e.respondWith(
        fetch(e.request)
            .then((response) => {
                // 仅缓存成功的同源基础响应，避免缓存错误页、重定向或不透明响应。
                if (response.ok && response.type === 'basic') {
                    const clone = response.clone();
                    e.waitUntil(
                        caches.open(CACHE_NAME).then((cache) => cache.put(e.request, clone))
                    );
                }
                return response;
            })
            .catch(() => {
                // 失败时用缓存
                return caches.match(e.request);
            })
    );
});
