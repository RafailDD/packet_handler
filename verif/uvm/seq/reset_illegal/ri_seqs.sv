package ph_ri_seqs_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import ph_items_pkg::*;
  import ph_rand_pkg::*;
  import ph_seqs_pkg::*;

  typedef enum int unsigned {
    RI_ML_VALID = 0,
    RI_ML_RANGE_LOW = 1,
    RI_ML_RANGE_HIGH = 2,
    RI_ML_COUNT_MISMATCH = 3,
    RI_ML_TIMING = 4,
    RI_ML_STILL_EMITTED = 5
  } ri_ml_kind_e;

  class ri_msglength_seq extends uvm_sequence#(ph_pkt);
    ri_ml_kind_e kind;
    int unsigned seed;
    ph_rand rng;

    `uvm_object_utils_begin(ri_msglength_seq)
      `uvm_field_enum(ri_ml_kind_e, kind, UVM_ALL_ON)
      `uvm_field_int(seed, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "ri_msglength_seq");
      super.new(name);
      kind = RI_ML_VALID;
      seed = 1;
    endfunction

    task automatic send(input int unsigned msg_length,
                        input int unsigned payload_len,
                        input bit [31:0] seq);
      ph_pkt p;
      p = make_pkt(msg_length, 1, seq, payload_len, 1'b0, 0, 1, rng);
      start_item(p);
      finish_item(p);
    endtask

    task body();
      rng = new(seed ^ 32'h0005_2eed);
      case (kind)
        RI_ML_VALID: begin
          send(9, 1, 32'd1);
          send(45, 37, 32'd2);
          send(12, 4, 32'd3);
          send(44, 36, 32'd4);
        end
        RI_ML_RANGE_LOW: begin
          send(0, 1, 32'd1);
          send(8, 4, 32'd2);
        end
        RI_ML_RANGE_HIGH: begin
          send(46, 37, 32'd1);
          send(65535, 1, 32'd2);
        end
        RI_ML_COUNT_MISMATCH: begin
          send(13, 9, 32'd1);
          send(44, 1, 32'd2);
        end
        RI_ML_TIMING: begin
          send(9, 8, 32'd1);
          send(9, 1, 32'd2);
          send(46, 37, 32'd3);
        end
        RI_ML_STILL_EMITTED: begin
          send(0, 4, 32'd1);
          send(46, 37, 32'd2);
          send(13, 9, 32'd3);
          send(12, 4, 32'd4);
        end
      endcase
    endtask
  endclass

endpackage
