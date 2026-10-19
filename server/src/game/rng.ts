// SplitMix64, bit-for-bit the same as the app's SeededRandom. BigInt keeps the 64-bit
// wrap-around exact.
const MASK = (1n << 64n) - 1n;

export class SeededRandom {
  private state: bigint;

  constructor(seed: bigint) {
    this.state = seed & MASK;
  }

  static fromText(text: string): SeededRandom {
    return new SeededRandom(fnv1a(text));
  }

  next(): bigint {
    this.state = (this.state + 0x9e3779b97f4a7c15n) & MASK;
    let z = this.state;
    z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & MASK;
    z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & MASK;
    return z ^ (z >> 31n);
  }

  /** Uniform double in [0, 1). */
  unit(): number {
    return Number(this.next() >> 11n) / 2 ** 53;
  }
}

/** 64-bit FNV-1a over the UTF-8 bytes of a string. */
export function fnv1a(s: string): bigint {
  let h = 0xcbf29ce484222325n;
  for (const b of new TextEncoder().encode(s)) {
    h ^= BigInt(b);
    h = (h * 0x100000001b3n) & MASK;
  }
  return h;
}
