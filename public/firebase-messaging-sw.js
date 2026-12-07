importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: "AIzaSyDUpDQiRQiWSjiRB5mG9om9wHuWPN9PF8c",
  authDomain: "pusher-1712b.firebaseapp.com",
  projectId: "pusher-1712b",
  storageBucket: "pusher-1712b.firebasestorage.app",
  messagingSenderId: "1004138433306",
  appId: "1:1004138433306:web:5dc979c9fd4c9bb737faa3"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage(function (payload) {
  if (payload.notification) return;
  const data = payload.data || {};
  self.registration.showNotification(data.title || 'Ugyon Update', {
    body: data.body || 'New disaster coordination update.',
    icon: 'asset/login_logo_pin.png',
    data: data
  });
});

self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (list) {
      for (var i = 0; i < list.length; i++) {
        if ('focus' in list[i]) return list[i].focus();
      }
      if (clients.openWindow) return clients.openWindow('dashboard');
    })
  );
});

