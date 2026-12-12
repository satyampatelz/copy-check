# Copy Check (app demo)

Offline nursery notebook checking app. Photograph a notebook line,
the app reads the handwriting and marks wrong letters with a red box.
Maths is checked by the app itself.

This is the first demo. The reading is a demo reading for now -
the real model will come next as a TFLite file inside the app.

## Run

```
flutter pub get
flutter run
```

## Test

```
flutter analyze
flutter test
```

## Files

- `lib/main.dart` - screens and demo flow
- `lib/checker.dart` - letter comparison and maths checking logic
- `test/checker_test.dart` - logic tests
- `test/widget_test.dart` - screen tests
