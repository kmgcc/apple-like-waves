export class BandLayout {
  public readonly edges: number[];
  public readonly parent: number[];
  public readonly binWidth: number;

  public static readonly defaultBaseEdges: readonly number[] = [
    20.0, 81.0, 170.0, 527.0, 1500.0, 4500.0, 10000.0,
  ];

  constructor(edges: number[], parent?: number[], binWidth = 0) {
    this.edges = edges;
    this.parent = parent ?? Array.from({ length: Math.max(0, edges.length - 1) }, (_, i) => i);
    this.binWidth = Number.isFinite(binWidth) && binWidth > 0 ? binWidth : 0;
  }

  public get count(): number {
    return Math.max(0, this.edges.length - 1);
  }

  public get centres(): number[] {
    const res: number[] = new Array(this.count);
    for (let i = 0; i < this.count; i++) {
      res[i] = Math.sqrt(Math.max(0, this.edges[i]) * Math.max(0, this.edges[i + 1]));
    }
    return res;
  }

  public get widths(): number[] {
    const res: number[] = new Array(this.count);
    for (let i = 0; i < this.count; i++) {
      res[i] = this.edges[i + 1] - this.edges[i];
    }
    return res;
  }

  public get octaves(): number[] {
    const res: number[] = new Array(this.count);
    for (let i = 0; i < this.count; i++) {
      res[i] = Math.log2(Math.max(1e-9, this.edges[i + 1]) / Math.max(1e-9, this.edges[i]));
    }
    return res;
  }

  public get densityScale(): number[] {
    const res: number[] = new Array(this.count);
    const defaultBase = BandLayout.defaultBaseEdges;
    for (let i = 0; i < this.count; i++) {
      const p = i < this.parent.length ? Math.min(Math.max(this.parent[i], 0), 5) : Math.min(Math.max(i, 0), 5);
      if (this.binWidth <= 0) {
        const pw = defaultBase[p + 1] - defaultBase[p];
        res[i] = pw / Math.max(1e-9, this.widths[i]);
      } else {
        const selfBins = this.binCount(this.edges[i], this.edges[i + 1]);
        const parentLo = p === 0 ? this.edges[0] : defaultBase[p];
        const parentBins = this.binCount(parentLo, defaultBase[p + 1]);
        res[i] = parentBins / selfBins;
      }
    }
    return res;
  }

  public binCount(lo: number, hi: number): number {
    if (this.binWidth <= 0 || !Number.isFinite(this.binWidth)) return 1.0;
    const first = Math.ceil(lo / this.binWidth);
    const last = Math.ceil(hi / this.binWidth);
    return Math.max(1.0, last - first);
  }

  public static smoothCal(
    v: readonly number[],
    f: number,
    baseEdges: readonly number[] = BandLayout.defaultBaseEdges
  ): number {
    if (v.length < 6 || baseEdges.length < 7) return v[0] ?? 0;
    const anchors: number[] = new Array(6);
    for (let i = 0; i < 6; i++) {
      anchors[i] = Math.log2(
        Math.sqrt(Math.max(1e-9, baseEdges[i]) * Math.max(1e-9, baseEdges[i + 1]))
      );
    }
    const safeF = Number.isFinite(f) ? Math.max(f, 1e-9) : 1e-9;
    const x = Math.log2(safeF);
    if (x <= anchors[0]) return v[0];
    if (x >= anchors[5]) return v[5];

    for (let i = 0; i < 5; i++) {
      if (x < anchors[i + 1]) {
        const span = anchors[i + 1] - anchors[i];
        if (span <= 0) return v[i];
        const t = (x - anchors[i]) / span;
        const s = t * t * (3.0 - 2.0 * t);
        return v[i] + (v[i + 1] - v[i]) * s;
      }
    }
    return v[5];
  }

  /**
   * Highest display low edge the band count can push to (60 Hz).
   * 60–81 Hz always holds an FFT bin on the kick-drum fundamental.
   */
  public static readonly adaptiveLowEdgeCeiling = 60.0;

  /**
   * Display low edge for `n` bands: the first bar spans as many octaves as an average bar,
   * so the edge rises as bars narrow — 40 Hz at 7 bands, about 52 Hz at 12, capped at
   * `adaptiveLowEdgeCeiling` from 18 on.
   */
  public static adaptiveLowEdge(
    n: number,
    floor: number,
    baseEdges: readonly number[] = BandLayout.defaultBaseEdges
  ): number {
    if (n <= 6 || baseEdges.length < 7 || !Number.isFinite(floor)) return floor;
    const ceiling = Math.max(floor, BandLayout.adaptiveLowEdgeCeiling);
    let low = Math.max(1e-3, floor);
    for (let pass = 0; pass < 8; pass++) {
      const width = Math.log2(baseEdges[6] / low) / n;
      low = Math.min(ceiling, Math.max(floor, baseEdges[1] / Math.pow(2.0, width)));
    }
    return low;
  }

  /**
   * Dynamic band layout for any band count. `lowEdge` is the floor of the display low edge;
   * wider counts raise it (`adaptiveLowEdge`).
   */
  public static make(
    n: number,
    binWidth: number,
    baseEdges: readonly number[] = BandLayout.defaultBaseEdges,
    lowEdge = 40.0
  ): BandLayout {
    const base = Array.from(baseEdges);
    if (n <= 6 || base.length < 7 || !Number.isFinite(binWidth) || binWidth <= 0) {
      return new BandLayout(
        base,
        Array.from({ length: Math.max(0, base.length - 1) }, (_, i) => i),
        binWidth
      );
    }

    const safeLowEdge = Number.isFinite(lowEdge) ? lowEdge : 40.0;
    const lo0 = Math.min(
      Math.max(BandLayout.adaptiveLowEdge(n, safeLowEdge, base), 20.0),
      base[1] * 0.9
    );
    const lows = Array.from({ length: 6 }, (_, i) => (i === 0 ? lo0 : base[i]));

    const firstBin = (p: number) => Math.ceil(lows[p] / binWidth - 1e-9);
    const lastBin = (p: number) => Math.ceil(base[p + 1] / binWidth - 1e-9);

    const avail = Array.from({ length: 6 }, (_, p) => Math.max(1, lastBin(p) - firstBin(p)));
    const oct = Array.from({ length: 6 }, (_, p) => Math.log2(base[p + 1] / lows[p]));
    const totalOct = oct.reduce((a, b) => a + b, 0.0);

    const ideal = oct.map((o) => (n * o) / totalOct);
    const alloc = Array.from({ length: 6 }, (_, p) =>
      Math.min(Math.max(1, Math.floor(ideal[p])), avail[p])
    );
    const carry = Array.from({ length: 6 }, (_, p) => ideal[p] - Math.floor(ideal[p]));
    let delta = n - alloc.reduce((a, b) => a + b, 0);

    while (delta > 0) {
      let bestCandidate = -1;
      let maxCarry = -Infinity;
      for (let p = 0; p < 6; p++) {
        if (alloc[p] < avail[p] && carry[p] > maxCarry) {
          maxCarry = carry[p];
          bestCandidate = p;
        }
      }
      if (bestCandidate === -1) break;
      alloc[bestCandidate] += 1;
      carry[bestCandidate] -= 1;
      delta -= 1;
    }

    while (delta < 0) {
      let bestCandidate = -1;
      let minCarry = Infinity;
      for (let p = 0; p < 6; p++) {
        if (alloc[p] > 1 && carry[p] < minCarry) {
          minCarry = carry[p];
          bestCandidate = p;
        }
      }
      if (bestCandidate === -1) break;
      alloc[bestCandidate] -= 1;
      carry[bestCandidate] += 1;
      delta += 1;
    }

    while (delta > 0) {
      let bestCandidate = -1;
      let minRatio = Infinity;
      for (let p = 0; p < 6; p++) {
        const ratio = oct[p] / alloc[p];
        if (ratio < minRatio) {
          minRatio = ratio;
          bestCandidate = p;
        }
      }
      if (bestCandidate === -1) break;
      alloc[bestCandidate] += 1;
      delta -= 1;
    }

    const edges: number[] = [];
    const parent: number[] = [];

    for (let p = 0; p < 6; p++) {
      const lo = lows[p];
      const hi = base[p + 1];
      const b0 = firstBin(p);
      const b1 = lastBin(p);
      const m = Math.max(1, Math.min(alloc[p], Math.max(1, b1 - b0)));

      const bounds: number[] = [b0];
      for (let j = 1; j < m; j++) {
        const hz = lo * Math.pow(hi / lo, j / m);
        let b = Math.ceil(hz / binWidth - 1e-9);
        const lastBound = bounds[bounds.length - 1] ?? b0;
        b = Math.max(b, lastBound + 1);
        b = Math.min(b, b1 - (m - j));
        bounds.push(b);
      }
      bounds.push(b1);

      for (let j = 0; j < m; j++) {
        const e = j === 0 ? lo : bounds[j] * binWidth;
        edges.push(Math.min(Math.max(e, lo), hi));
        parent.push(p);
      }
    }
    edges.push(base[6]);

    return new BandLayout(edges, parent, binWidth);
  }

  public isWholeParentBand(
    index: number,
    baseEdges: readonly number[] = BandLayout.defaultBaseEdges
  ): boolean {
    if (index < 0 || index >= this.parent.length || index + 1 >= this.edges.length || baseEdges.length < 7) {
      return false;
    }
    const p = Math.min(Math.max(this.parent[index], 0), 5);
    return (
      Math.abs(this.edges[index] - baseEdges[p]) < 0.01 &&
      Math.abs(this.edges[index + 1] - baseEdges[p + 1]) < 0.01
    );
  }
}
