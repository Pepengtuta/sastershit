        <div class="footer-text">Coordination and mechanism</div>
    </main>
</div>
<script src="asset/vendor/bootstrap/js/bootstrap.bundle.min.js"></script>
<script src="asset/js/app.js"></script>
<script>
(function () {
    var page = location.pathname.split('/').pop().replace(/\.php$/i, '');
    var watchPages = ['dashboard', 'incident-reports', 'health-reports', 'alert', 'barangay-alerts'];
    var shouldReload = watchPages.indexOf(page) !== -1;

    // Per-event alarm sound. Foreground only: browsers cannot loop from the
    // service worker and block audio until the user interacts with the page.
    var alarmAudio = null;
    function stopAlarm() {
        if (alarmAudio) { alarmAudio.pause(); alarmAudio.currentTime = 0; alarmAudio = null; }
        var b = document.getElementById('obilakAlarmBanner');
        if (b) b.remove();
    }
    window.sasterStopAlarm = stopAlarm;
    function showAlarmBanner(title, body) {
        var b = document.getElementById('obilakAlarmBanner');
        if (!b) {
            b = document.createElement('div');
            b.id = 'obilakAlarmBanner';
            b.style.cssText = 'position:fixed;top:0;left:0;right:0;z-index:3000;background:#c82333;color:#fff;padding:14px 18px;display:flex;align-items:center;gap:12px;box-shadow:0 4px 12px rgba(0,0,0,.3);';
            document.body.appendChild(b);
        }
        b.innerHTML = '<div style="flex:1"><strong>' + (title || 'Emergency Alert') + '</strong><div style="opacity:.9;font-size:13px">' + (body || '') + '</div></div>'
            + '<button type="button" onclick="sasterStopAlarm()" style="border:0;border-radius:6px;padding:10px 16px;background:#fff;color:#c82333;font-weight:800;cursor:pointer;">STOP</button>';
    }
    function sasterPlayAlarm(type, title, body) {
        stopAlarm();
        var file = type === 'alert' ? 'alert' : type === 'status' ? 'report_status' : 'report';
        alarmAudio = new Audio('asset/sounds/' + file + '.mp3');
        if (type !== 'status') alarmAudio.loop = true;
        alarmAudio.play().catch(function () {});
        showAlarmBanner(title, body);
    }
    // Unlock audio on the first click so later pushes can play without a gesture.
    document.addEventListener('click', function () {
        var a = new Audio('asset/sounds/report_status.mp3');
        a.volume = 0;
        a.play().catch(function () {});
    }, { once: true });

    function isUserBusy() {
        if (document.querySelector('.modal.show')) return true;
        var el = document.activeElement;
        return el && /^(INPUT|TEXTAREA|SELECT)$/i.test(el.tagName);
    }

    function notifyOrRefresh(title, body) {
        if (shouldReload && !isUserBusy() && !alarmAudio) {
            location.reload();
            return;
        }
        var toast = document.getElementById('obilakPushToast');
        if (!toast) {
            toast = document.createElement('div');
            toast.id = 'obilakPushToast';
            toast.style.cssText = 'position:fixed;bottom:18px;right:18px;z-index:2000;background:#2f3439;color:#fff;padding:12px 16px;border-radius:8px;box-shadow:3px 3px 0 #c82333;font-size:13px;max-width:320px;display:flex;align-items:center;gap:12px;';
            document.body.appendChild(toast);
        }
        toast.innerHTML = '<div><strong>' + (title || 'Update') + '</strong><div style="opacity:.85">' + (body || 'New data available.') + '</div></div>'
            + '<button type="button" onclick="location.reload()" style="border:0;border-radius:6px;padding:6px 10px;background:#c82333;color:#fff;font-weight:700;cursor:pointer;">Refresh</button>';
    }

    // 1. 60s fallback poll (offline LAN / blocked notifications)
    var lastSnap = null;
    function pollLive() {
        if (document.hidden) return;
        fetch('live-check.php', { credentials: 'same-origin' })
            .then(function (r) { return r.ok ? r.json() : null; })
            .then(function (d) {
                if (!d || !d.ok) return;
                var snap = d.latest_report_id + ':' + d.latest_log_id + ':' + d.latest_alert_id;
                if (lastSnap !== null && snap !== lastSnap) {
                    notifyOrRefresh('New Update', 'Incident or alert data changed.');
                }
                lastSnap = snap;
            })
            .catch(function () {});
    }
    pollLive();
    setInterval(pollLive, 60000);

    // 2. FCM Web Push (HTTPS or localhost only)
    var canSw = 'serviceWorker' in navigator && 'Notification' in window
        && (location.protocol === 'https:' || location.hostname === 'localhost' || location.hostname === '127.0.0.1');
    if (!canSw) return;

    function loadScript(src) {
        return new Promise(function (resolve, reject) {
            var s = document.createElement('script');
            s.src = src;
            s.onload = resolve;
            s.onerror = reject;
            document.head.appendChild(s);
        });
    }

    loadScript('https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js')
        .then(function () { return loadScript('https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js'); })
        .then(function () { return navigator.serviceWorker.register('firebase-messaging-sw.js'); })
        .then(function (reg) {
            firebase.initializeApp({
                apiKey: "AIzaSyDUpDQiRQiWSjiRB5mG9om9wHuWPN9PF8c",
                authDomain: "pusher-1712b.firebaseapp.com",
                projectId: "pusher-1712b",
                storageBucket: "pusher-1712b.firebasestorage.app",
                messagingSenderId: "1004138433306",
                appId: "1:1004138433306:web:5dc979c9fd4c9bb737faa3"
            });
            var messaging = firebase.messaging();
            messaging.onMessage(function (payload) {
                var n = payload.notification || payload.data || {};
                var data = payload.data || {};
                if (data.type) {
                    sasterPlayAlarm(data.type, n.title, n.body);
                    return;
                }
                notifyOrRefresh(n.title, n.body);
            });
            if (Notification.permission === 'denied') return null;
            return Notification.requestPermission().then(function (perm) {
                if (perm !== 'granted') return null;
                return messaging.getToken({
                    vapidKey: 'BOtmYJ7VFaMf8M6VrwoA9xKUZMHwnkWeed-nGnpb-k9Kj7EzVauwlttcIII9eHDhHvwFlSm0oZz2LHD2KCEF47w',
                    serviceWorkerRegistration: reg
                });
            });
        })
        .then(function (token) {
            if (!token) return;
            var key = 'obilak_fcm_sub_' + token.slice(0, 16);
            if (sessionStorage.getItem(key) === '1') return;
            fetch('../api/subscribe_fcm_topic.php', {
                method: 'POST',
                credentials: 'same-origin',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ token: token })
            }).then(function (r) { return r.json(); }).then(function (res) {
                if (res && res.success) sessionStorage.setItem(key, '1');
            }).catch(function () {});
        })
        .catch(function () {});
})();
</script>
</body>
</html>
