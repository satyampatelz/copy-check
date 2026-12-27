# Copy Check

Offline handwriting checking for nursery children.

Photograph a notebook page. The app finds every written line, reads each
line on the phone itself (no internet), and marks it against the correct
text the teacher types:

- **Green** = correct
- **Yellow** = not sure — teacher, please check this letter
- **Red box** = wrong letter, shown on the photo of the line itself

Simple maths (for example `12+5=17`) is also checked by normal code from
what the child wrote. The app never auto-corrects: the raw reading is
compared with the correct text, so a wrong letter stays wrong.

## How to test

1. Install the APK (arm64 build, fits almost every modern phone).
2. Open the app and tap **Camera** or **Gallery**.
3. Take a straight, clear photo of the full notebook page in good light.
4. Type the correct lines, one per row, in order, top line first.
   The count must match the lines found on the page; if it does not,
   marking stays paused and the app only shows what it read.
5. Tap **Check**. Each line shows its photo strip, what the app read,
   its own correct-text box, and the green / yellow / red result.

## How it works

- Line finding is classical image maths on the phone: ink is found
  against the local paper brightness (light pencil and shadow both
  work), the printed red margin is removed and dark ruled lines are
  faded inside each line strip (a dark rule otherwise joins words
  together and spaces disappear), a small
  photo tilt is straightened, and touching lines are split.
- Reading is a CRNN + CTC model (about 5.66M parameters, fp32 ONNX,
  opset 13) shipped inside the app. One line at a time is resized to
  height 48 keeping its shape, placed on the left of a 512-wide page,
  ink = 1, paper = 0.
- Charset: English letters, digits, and `+-x= .,!?'-` (73 characters
  plus the CTC blank). Hindi is a separate model, not in this build.

## Model numbers (honest)

Shipped model (v10, `app/assets/copycheck.onnx`, 27 Dec 2026):

- Trained on 1,336 labelled real children's notebook lines from
  181 pages (953 clean + 383 uncertain; page-wise train/test split,
  no names or faces; the photos themselves are private and are not
  in this repo), mixed with synthetic lines and IAM. Most real lines
  are one older child's English cursive, so the held-out number
  measures same-child reading, not yet new-child reading.
- Held-out real lines (136) letter accuracy: **0.265** in the
  training notebook, **0.234** locally through the app's own Dart
  preprocessing. The previous shipped model (v9) scored **0.239** /
  **0.202** on the same held-out lines, so v10 is better, but still
  weak on joined cursive: only 3 of 136 held-out lines were read
  exactly locally.
- IAM real handwriting letter accuracy: **0.442**
  (IAM is adult cursive, harder and different from nursery print)
- Held-out synthetic simple-word letter accuracy: **0.994**
- Built-in test page (6 lines: `apple mango`, `black duck`, `cet`,
  `12+5=17`, `school bag`, `red blue green`): **6/6 lines read exactly**
  through the app's Dart preprocessing path, verified locally
  before shipping.

Earlier candidates: v6 reached IAM **0.520** but read the test page
4/6; v7 reached **0.290** on held-out real lines but read the test
page 2/6; v9 (shipped 24 Dec) kept the test page at 6/6 with
held-out real **0.211** locally on the first data batch. More real
notebook data, from more children, is still the main need.

## Honest limits

- English print letters, digits and simple maths only. No Hindi yet.
- Real children's handwriting is messier than the training data.
  Training has started on real notebook lines (see above), but a few
  hundred lines is far from enough; thousands more real lines (with
  school permission, no names or faces) are needed for full power.
- Very light pencil, heavy shadow, strong tilt, or lines touching
  each other can still cause a wrong reading. Yellow "not sure"
  letters always need the teacher's eye.
- At most 20 lines are checked from one photo; the app says so when
  a page has more, instead of silently dropping lines.
- The APK is a debug build, so it is large. It carries only arm64 native libraries
  so it fits a normal modern phone, not old 32-bit phones.

## Folders

- `app/` — Flutter mobile app (model in `app/assets/copycheck.onnx`)
- `model/` — training notebooks (v10 shipped; real-data notebooks stay
  private because they contain children's handwriting)
- `data/` — synthetic handwriting data
- `docs/` — project notes, data plan and permission letter
