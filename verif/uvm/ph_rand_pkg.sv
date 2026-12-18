// ph_rand_pkg.sv — small self-contained PRNG (xorshift32) so that stimulus
// randomization is identical for a given +SEED= on every simulator
// (Verilator, xezim), independent of each tool's built-in RNG.
package ph_rand_pkg;

  class ph_rand;
    bit [31:0] s;

    function new(int unsigned seed);
      s = (seed == 0) ? 32'h9E3779B9 : seed;
    endfunction

    function bit [31:0] next();
      s ^= (s << 13);
      s ^= (s >> 17);
      s ^= (s << 5);
      return s;
    endfunction

    // uniform in the inclusive range [lo, hi]
    function int unsigned range(int unsigned lo, int unsigned hi);
      if (hi <= lo) return lo;
      return lo + (next() % (hi - lo + 1));
    endfunction

    // true with probability pct/100
    function bit chance(int unsigned pct);
      return ((next() % 100) < pct);
    endfunction
  endclass

endpackage
