# ChatterBee মোবাইল অ্যাপ: Claude agent সেটআপ আর প্রতিদিনের কমান্ড

এই ফোল্ডারের ফাইলগুলো অ্যাপ ডেভেলপারের জন্য। এগুলো দিয়ে আপনার অ্যাপ রিপোর Claude Code agent শেয়ার করা পাইপলাইন ডক দেখে Core-First redesign-এর বাকি কাজ (M-1 থেকে M-11) করবে। agent সবসময় বাংলায় কথা বলবে।

- পাইপলাইন ডক: https://claude.ai/artifact/U5FNSavUduRJNvrsEvgA1H

| ফাইল | কী | আপনার অ্যাপ রিপোতে কোথায় রাখবেন |
|---|---|---|
| `chatterbee-pipeline-agent.md` | agent-এর স্থায়ী নির্দেশনা: ভাষা, নিয়ম, কাজের ক্রম | `docs/chatterbee-pipeline-agent.md` |
| `chatterbee-sync.md` | `/chatterbee-sync` কমান্ড: ডকের নতুন আপডেট নিয়ে কাজ শুরু করে | `.claude/commands/chatterbee-sync.md` |

## আজ একবার: সেটআপ

1. ফাইল দুটো উপরের টেবিলের জায়গায় কপি করুন। আপনার অ্যাপ রিপোর root থেকে:

   ```bash
   mkdir -p docs .claude/commands
   cp <এই ফোল্ডার>/chatterbee-pipeline-agent.md docs/chatterbee-pipeline-agent.md
   cp <এই ফোল্ডার>/chatterbee-sync.md .claude/commands/chatterbee-sync.md
   ```

2. অ্যাপ রিপোর root-এর `CLAUDE.md`-তে এই লাইনটা যোগ করুন। ফাইল না থাকলে বানিয়ে নিন। এতে প্রতিটা সেশনে নির্দেশনা নিজে থেকে লোড হবে।

   ```markdown
   @docs/chatterbee-pipeline-agent.md
   ```

3. পাইপলাইন ডকটা আপনার claude.ai অ্যাকাউন্টের সাথে edit access দিয়ে শেয়ার করা আছে কিনা দেখুন। না থাকলে backend টিমকে বলুন।

4. Claude Code-এ ওই একই claude.ai অ্যাকাউন্টে login থাকুন। তারপর Claude Code-এর ভেতরে `/mcp` লিখে দেখুন **Claude Docs** connected আছে কিনা। না থাকলে agent ডক পড়তে পারবে না, আর থেমে গিয়ে আপনাকে জানাবে।

5. প্রথম সেশন চালু করুন:

   ```bash
   cd <আপনার অ্যাপ রিপো>
   claude "/chatterbee-sync"
   ```

   প্রথমবার agent এগুলো করবে:
   - পুরো ডক পড়ে বাংলায় সারাংশ দেবে;
   - আপনার রিপো ঘুরে দেখবে;
   - M-1 থেকে M-11 কোন ফাইলে পড়বে তার টেবিল দেবে;
   - অবস্থা মনে রাখার ফাইল `docs/chatterbee-pipeline-state.md` বানাবে।

   তারপর আপনার অনুমোদনের অপেক্ষা করবে।

## পরের দিন থেকে: একটা কমান্ড

```bash
cd <আপনার অ্যাপ রিপো>
claude "/chatterbee-sync"
```

agent নিজে থেকে যা করবে:
1. আগের দিন কোথায় থেমেছিল, `docs/chatterbee-pipeline-state.md` থেকে দেখবে।
2. পাইপলাইন ডকে শেষবারের পর কী বদলেছে, পড়বে: নতুন version, API-র পরিবর্তন, ক্লায়েন্টের উত্তর, test server হাতে আসা।
3. বাংলায় ছোট একটা সারাংশ দেবে।
4. আগের দিনের অনুমোদিত কাজ থাকলে সেটা সরাসরি চালিয়ে যাবে। নতুন task হলে পরিকল্পনা দেখিয়ে আপনার অনুমোদন চাইবে।

পরিকল্পনা দেখিয়েই সরাসরি কাজ শুরু করাতে চাইলে:

```bash
claude "/chatterbee-sync auto"
```

`auto` দিলেও নতুন library যোগ করা, ডকের বাইরের কোনো কাজ আর commit-এর আগে agent অনুমতি চাইবে।

Claude Code আগে থেকেই খোলা থাকলে, বা VS Code-এর Claude প্যানেলে, শুধু লিখুন: `/chatterbee-sync` অথবা `/chatterbee-sync auto`।

## দিনের মধ্যে কাজে লাগবে এমন কথা

| আপনি লিখবেন | agent যা করবে |
|---|---|
| `ঠিক আছে, শুরু করো` | দেখানো পরিকল্পনা অনুযায়ী task শুরু করবে |
| `M-3 শুরু করো` | ক্রম বাদ দিয়ে ওই task-এর পরিকল্পনা দেবে |
| `ডকে M-2 Done করে দাও` | পাইপলাইন ডকে শুধু ওই task-এর Status বদলাবে |
| `backend টিমের জন্য প্রশ্নগুলো দাও` | জমে থাকা অমিল আর প্রশ্ন ইংরেজি খসড়াসহ দেবে |
| `commit করো` | ছোট, conventional-commit format-এ commit করবে |
| `আজকের মতো শেষ` | state ফাইল আপডেট করে দিনের রিপোর্ট দেবে |

গতকালের কথোপকথন হুবহু ফিরিয়ে আনতে চাইলে `claude --continue` চালান। তবে নতুন দিনে `/chatterbee-sync` দিয়ে শুরু করাই ভালো, কারণ এটা ডকের নতুন আপডেট মিলিয়ে নেয়।

## মনে রাখবেন
- প্রতিদিন কাজ শেষে `আজকের মতো শেষ` লিখবেন, যাতে পরের দিন agent ঠিক জায়গা থেকে শুরু করতে পারে।
- `docs/chatterbee-pipeline-state.md` commit করে রাখলে অন্য কম্পিউটার থেকেও একই জায়গা থেকে কাজ চলবে।
- agent ডকে শুধু M-task-এর Status আর test-এর Result বদলায়। API বা slot নিয়ে কোনো প্রশ্ন থাকলে backend টিমকে জানান। backend টিম ডকের নতুন version দিলে পরের `/chatterbee-sync` নিজে থেকে সেটা ধরবে।
