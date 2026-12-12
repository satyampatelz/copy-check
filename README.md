# Copy Check

Offline Hindi + English handwriting verification for nursery children.

Photograph a notebook page. The app reads the handwriting on the phone itself,
marks wrong letters with a red box, checks simple maths, and answers in three
ways: Correct, Wrong, or Uncertain - teacher please check.

## How it works

- Detector (DBNet + MobileNet) finds the text lines.
- Recognizer (CRNN + CTC) reads one line at a time.
- No auto-correction: the raw reading is compared with the correct text.
- Maths is read by the model and verified by normal code.
- The trained model ships inside the Flutter app as a TFLite file.
  No internet is needed.

## Folders

- `app/` - Flutter mobile app
- `model/` - training code and trained model files
- `data/` - synthetic and real handwriting data
- `docs/` - project notes and briefs

## Status

First model training on synthetic data (3,000 lines) started 12 Dec 2026.
Real children's notebook data and the Hindi model come next.
