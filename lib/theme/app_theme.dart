name: universal_messenger
description: Universal Messenger with Audio/Video Calls and Fast File Sharing.
publish_to: 'none'
version: 16.0.5+21

environment:
  sdk: '>=3.3.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  firebase_core: ^3.6.0
  firebase_auth: ^5.3.1
  cloud_firestore: ^5.4.4
  firebase_messaging: ^15.1.3
  googleapis_auth: ^1.6.0
  flutter_local_notifications: ^19.0.0
  video_player: ^2.9.2
  agora_rtc_engine: ^6.3.2
  crypto: ^3.0.3
  permission_handler: ^11.3.1
  google_fonts: any
  dio: any
  file_picker: ^10.3.10
  url_launcher: any

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^4.0.0

flutter:
  uses-material-design: true
  assets:
    - assets/themes/day_bg.png
    - assets/themes/night_bg.png
