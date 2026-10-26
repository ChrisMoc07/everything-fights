/**
 * Checks short free text players send each other (offer notes). Trade scams usually start by
 * moving the conversation somewhere else, so links, emails, phone numbers and @handles are out.
 * Extra banned words come from the BLOCKED_WORDS setting.
 */
export type TextProblem = "LINK" | "CONTACT" | "BLOCKED_WORD" | "TOO_LONG";

const LINK = /(https?:\/\/|www\.|\b[a-z0-9-]+\.(com|net|org|io|gg|me|ly|co|app|xyz)\b)/i;
const EMAIL = /[^\s@]+@[^\s@]+\.[a-z]{2,}/i;
const PHONE = /(\+?\d[\s().-]?){7,}/;
const HANDLE = /(^|\s)@[a-z0-9_.]{3,}/i;

export class TextGuard {
  private readonly words: string[];

  constructor(blockedWords: string[] = [], readonly maxLength = 140) {
    this.words = blockedWords.map((w) => w.trim().toLowerCase()).filter(Boolean);
  }

  static fromEnv(list: string | undefined, maxLength?: number): TextGuard {
    return new TextGuard((list ?? "").split(","), maxLength);
  }

  check(text: string): TextProblem | null {
    if (text.length > this.maxLength) return "TOO_LONG";
    if (EMAIL.test(text)) return "CONTACT"; // before links: an email has a domain in it
    if (LINK.test(text)) return "LINK";
    if (PHONE.test(text) || HANDLE.test(text)) return "CONTACT";
    // letters only, so "b.a.d" and "BAD" both match "bad"
    const flat = text.toLowerCase().replace(/[^a-z]/g, "");
    const tokens = text.toLowerCase().split(/[^a-z]+/);
    for (const w of this.words) if (tokens.includes(w) || (w.length >= 5 && flat.includes(w))) return "BLOCKED_WORD";
    return null;
  }
}
