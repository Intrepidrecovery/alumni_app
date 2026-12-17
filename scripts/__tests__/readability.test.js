const {
  grade,
  syllables,
  words,
  sentenceCount,
  isSentence,
  extract,
  report
} = require("../readability");

describe("scripts/readability.js", () => {
  it("counts syllables with the documented heuristic", () => {
    expect(syllables("cat")).toBe(1);
    expect(syllables("water")).toBe(2);
    expect(syllables("recovery")).toBe(4);
    expect(syllables("make")).toBe(1); // silent e
    expect(syllables("check-in")).toBe(2); // hyphen parts added
    expect(syllables("AM")).toBe(2); // spelled out
    expect(syllables("988")).toBe(3);
    expect(syllables("8:00")).toBe(1);
  });

  it("splits words and sentences", () => {
    expect(words("Mon–Fri, 8:00 AM–5:00 PM MT.")).toEqual([
      "Mon",
      "Fri",
      "8:00",
      "AM",
      "5:00",
      "PM",
      "MT"
    ]);
    expect(sentenceCount("Need help now? Call or text 988.")).toBe(2);
    expect(sentenceCount("Opening your link…")).toBe(1);
    expect(isSentence("Sign out")).toBe(false);
    expect(isSentence("Thanks for checking in.")).toBe(true);
  });

  it("grades known sentences with Flesch-Kincaid", () => {
    // 6 words, 1 sentence, 6 syllables: 0.39*6 + 11.8*1 - 15.59 = -1.45 (rounds to -1.4)
    expect(grade("The cat sat on the mat.")).toEqual({
      words: 6,
      sentences: 1,
      syllables: 6,
      grade: -1.4
    });
    // A long, wordy sentence grades well above grade 7.
    const hard = grade(
      "Confidential treatment referral information is available continuously throughout the organization."
    );
    expect(hard.grade).toBeGreaterThan(12);
    // A plain one stays low.
    expect(grade("Call or text 988, any time.").grade).toBeLessThan(4);
  });

  it("finds the app copy and meets the reading-level targets", () => {
    const items = extract();
    const sources = new Set(items.map((i) => i.source.split(" ")[0]));
    expect([...sources].some((s) => s.includes("Alumni_Daily_Reading"))).toBe(
      true
    );
    expect([...sources].some((s) => s.endsWith("alumniSupport.js"))).toBe(true);
    const r = report(items);
    expect(r.over.map((o) => o.text)).toEqual([]);
    expect(r.overall).toBeLessThanOrEqual(6.5);
    expect(r.mean).toBeLessThanOrEqual(6.5);
    expect(r.wordsPerSentence).toBeLessThanOrEqual(14);
  });
});
