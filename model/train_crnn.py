# Copy Check - first CRNN + CTC training (run on AIKosh Basic GPU)
# Data: data/synthetic/labels.csv + line images (512x64)
import csv, os, random
import torch
import torch.nn as nn
from PIL import Image
from torch.utils.data import Dataset, DataLoader

CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-x= "
CHAR2IDX = {c: i + 1 for i, c in enumerate(CHARS)}  # 0 = CTC blank
IDX2CHAR = {i: c for c, i in CHAR2IDX.items()}
DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
print("device:", DEVICE, torch.cuda.get_device_name(0) if DEVICE == "cuda" else "")

class LineData(Dataset):
    def __init__(self, rows, folder):
        self.rows, self.folder = rows, folder
    def __len__(self):
        return len(self.rows)
    def __getitem__(self, i):
        name, text = self.rows[i]
        img = Image.open(os.path.join(self.folder, name)).convert("L").resize((256, 48))
        x = 1.0 - torch.tensor(list(img.getdata()), dtype=torch.float32).view(1, 48, 256) / 255.0  # ink = 1, paper = 0
        y = torch.tensor([CHAR2IDX[c] for c in text if c in CHAR2IDX], dtype=torch.long)
        return x, y, text

def collate(batch):
    xs = torch.stack([b[0] for b in batch])
    ys = torch.cat([b[1] for b in batch])
    ylens = torch.tensor([len(b[1]) for b in batch], dtype=torch.long)
    return xs, ys, ylens, [b[2] for b in batch]

class CRNN(nn.Module):
    def __init__(self):
        super().__init__()
        self.cnn = nn.Sequential(
            nn.Conv2d(1, 32, 3, padding=1), nn.ReLU(), nn.MaxPool2d(2, 2),      # 24x128
            nn.Conv2d(32, 64, 3, padding=1), nn.BatchNorm2d(64), nn.ReLU(), nn.MaxPool2d(2, 2),  # 12x64
            nn.Conv2d(64, 128, 3, padding=1), nn.BatchNorm2d(128), nn.ReLU(), nn.MaxPool2d((2, 1)),  # 6x64
            nn.Conv2d(128, 128, 3, padding=1), nn.ReLU(), nn.MaxPool2d((2, 1)), # 3x64
            nn.Conv2d(128, 256, (3, 1)), nn.ReLU(),                              # 1x64
        )
        self.rnn = nn.LSTM(256, 128, num_layers=2, bidirectional=True, batch_first=True)
        self.out = nn.Linear(256, len(CHARS) + 1)
    def forward(self, x):
        f = self.cnn(x).squeeze(2).permute(0, 2, 1)  # batch, time=64, 256
        f, _ = self.rnn(f)
        return self.out(f).log_softmax(2)            # batch, time, classes

def decode(logits):
    best = logits.argmax(2).tolist()
    texts = []
    for row in best:
        out, prev = [], 0
        for i in row:
            if i != 0 and i != prev:
                out.append(IDX2CHAR[i])
            prev = i
        texts.append("".join(out).strip())
    return texts

def main():
    folder = "data/synthetic"
    with open(os.path.join(folder, "labels.csv")) as f:
        rows = [(r["image"], r["text"]) for r in csv.DictReader(f)]
    random.seed(42); random.shuffle(rows)
    cut = int(len(rows) * 0.9)
    train_rows, test_rows = rows[:cut], rows[cut:]
    train_dl = DataLoader(LineData(train_rows, folder), batch_size=32, shuffle=True, collate_fn=collate)
    test_dl = DataLoader(LineData(test_rows, folder), batch_size=32, collate_fn=collate)

    model = CRNN().to(DEVICE)
    print("params:", sum(p.numel() for p in model.parameters()))
    opt = torch.optim.Adam(model.parameters(), lr=0.0005)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=80)
    loss_fn = nn.CTCLoss(blank=0, zero_infinity=True)

    for epoch in range(int(os.environ.get("EPOCHS", "30"))):
        model.train(); total = 0
        for xs, ys, ylens, _ in train_dl:
            xs, ys = xs.to(DEVICE), ys.to(DEVICE)
            logits = model(xs)
            xlens = torch.full((xs.size(0),), logits.size(1), dtype=torch.long)
            loss = loss_fn(logits.permute(1, 0, 2), ys, xlens, ylens)
            opt.zero_grad(); loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 5)
            opt.step()
            total += loss.item()
        if epoch % 5 == 0 or epoch == int(os.environ.get("EPOCHS", "30")) - 1:
            model.eval(); correct = chars = 0; examples = []
            with torch.no_grad():
                for xs, _, _, texts in test_dl:
                    pred = decode(model(xs.to(DEVICE)))
                    for p, t in zip(pred, texts):
                        correct += sum(1 for a, b in zip(p, t) if a == b)
                        chars += max(len(t), 1)
                        if len(examples) < 5:
                            examples.append((t, p))
            print(f"epoch {epoch} loss {total/len(train_dl):.3f} test letter-acc {correct/chars:.3f}")
            for t, p in examples:
                print("  true:", t, "| pred:", p)
        sched.step()
        torch.save(model.state_dict(), "copycheck_crnn.pt")  # checkpoint every epoch

    print("saved copycheck_crnn.pt - DOWNLOAD THIS FILE before session ends")

if __name__ == "__main__":
    main()
