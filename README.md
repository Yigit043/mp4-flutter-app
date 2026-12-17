# Digi Artist – Flutter app (Mini Project 4)

Mobile frontend of my artist chatbot (EE471 Mini Project 4). It is the Mini Project 3 web page
rebuilt in Flutter for Android.

| Part of the screen | What it does | Server |
|---|---|---|
| Voice input button | Speech to text **on the phone** (`speech_to_text` package); the words appear in the chat input box | – |
| Send message button | Sends the chat to the chatbot (SmolLM2-360M-Instruct) | Backend server 1 (my PC) `POST /api/chat` |
| Prompt box + Paint button | Generates an image with Stable Diffusion (sd-turbo) | Backend server 1 (my PC) `POST /api/image` |
| colorize button | Sends the AI image to the cloud: first its resolution, then its grayscale version | Backend server 2 (cloud VM) `POST /get/resolution`, `POST /convert/grayscale` |

The server addresses can be changed with the ⚙ button. Defaults:

- Backend server 1: `http://192.168.137.1:5000` – my PC; the phone is connected to the PC's
  Windows mobile hotspot, so both are in the same `192.168.137.x` network.
- Backend server 2: the public IP of the cloud VM.

## Run

```
flutter pub get
flutter run          # phone connected with USB debugging
```

## Android settings

`android/app/src/main/AndroidManifest.xml` adds the `INTERNET` and `RECORD_AUDIO` permissions,
`usesCleartextTraffic="true"` (the servers use plain HTTP) and a `<queries>` entry for the
Android speech recognition service.

## Related repositories

- Backend server 1: https://github.com/Yigit043/mp4-backend-local
- Backend server 2: https://github.com/Yigit043/backend-cloud
