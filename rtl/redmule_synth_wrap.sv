// Copyright 2026 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Flat synthesis wrapper around redmule_mm_wrap for open-source synthesis
// (Yosys + SG13G2).  It
//   1) flattens the two interface ports (hci_core_intf.initiator TCDM master
//      and hwpe_ctrl_intf_periph.slave HWPE-ctrl target) into scalar signals,
//      so the synthesized netlist has plain logic ports, and
//   2) provides concrete TCDM size parameters (redmule_mm_wrap defaults the
//      hci_size_parameter_t struct to '0, which yields an undefined DW/BW
//      division).
//
// The parameter set mirrors redmule_mm_wrap; the TCDM geometry is fixed to
// the PULP default (DW=32, AW=32, BW=8, UW=1, IW=8, EW=1, EHW=1, FD=0).

`include "hci_helpers.svh"

module redmule_synth_wrap
  import fpnew_pkg::*;
  import redmule_pkg::*;
  import hci_package::*;
  import hwpe_ctrl_package::*;
#(
  parameter int unsigned  DataW                   = MaxDataW,
  parameter int unsigned  MisalignedAccessSupport = MisalignedAccessSupportDefault,
  parameter bit           EnableReordering        = 1'b0,
  parameter fp_format_e   FpFormat                = FP16,
  parameter int unsigned  Height                  = MaxDim,
  parameter int unsigned  Width                   = MaxDim,
  parameter int unsigned  NumPipeRegs             = MaxPipeRegs-1,
  parameter pipe_config_t PipeConfig              = DISTRIBUTED,
  parameter int unsigned  EccChunkSize            = 32,
  parameter bit           LatchBuffers            = 0,
  parameter fpnew_pkg::fmt_logic_t  FpFmtConfig   = 6'b001101,
  parameter fpnew_pkg::ifmt_logic_t IntFmtConfig  = 4'b1000,
  // TCDM geometry (PULP defaults)
  parameter int unsigned  TCDM_DW  = 32,
  parameter int unsigned  TCDM_AW  = 32,
  parameter int unsigned  TCDM_BW  = 8,
  parameter int unsigned  TCDM_UW  = 1,
  parameter int unsigned  TCDM_IW  = 8,
  parameter int unsigned  TCDM_EW  = 1,
  parameter int unsigned  TCDM_EHW = 1,
  parameter int unsigned  TCDM_FD  = 0
)(
  input  logic                 clk_i,
  input  logic                 rst_ni,
  input  logic                 test_mode_i,
  output logic                 busy_o,
  output logic                 evt_o,
  // Synchronization ports
  output logic                 sync_o,
  input  logic                 sync_i,
  // TCDM master ports (flattened hci_core_intf.initiator)
  output logic                 tcdm_req,
  input  logic                 tcdm_gnt,
  output logic [TCDM_AW-1:0]   tcdm_add,
  output logic                 tcdm_wen,      // 1: load, 0: store
  output logic [TCDM_DW-1:0]   tcdm_data,
  output logic [TCDM_DW/TCDM_BW-1:0] tcdm_be,
  output logic [TCDM_UW-1:0]   tcdm_user,
  output logic [TCDM_IW-1:0]   tcdm_id,
  output logic                 tcdm_r_ready,
  input  logic [TCDM_DW-1:0]   tcdm_r_data,
  input  logic                 tcdm_r_valid,
  input  logic [TCDM_UW-1:0]   tcdm_r_user,
  input  logic [TCDM_IW-1:0]   tcdm_r_id,
  input  logic                 tcdm_r_opc,
  output logic [TCDM_EW-1:0]   tcdm_ecc,
  input  logic [TCDM_EW-1:0]   tcdm_r_ecc,
  output logic [TCDM_EHW-1:0]  tcdm_ereq,
  input  logic [TCDM_EHW-1:0]  tcdm_egnt,
  input  logic [TCDM_EHW-1:0]  tcdm_r_evalid,
  output logic [TCDM_EHW-1:0]  tcdm_r_eready,
  // HWPE-ctrl target ports (flattened hwpe_ctrl_intf_periph.slave)
  input  logic                 target_req,
  output logic                 target_gnt,
  input  logic [31:0]          target_add,
  input  logic                 target_wen,
  input  logic [3:0]           target_be,
  input  logic [31:0]          target_data,
  input  logic                 target_id,
  output logic [31:0]          target_r_data,
  output logic                 target_r_valid,
  output logic                 target_r_id
);

  // TCDM interface instance (concrete geometry)
  hci_core_intf #(
    .DW  ( TCDM_DW  ),
    .AW  ( TCDM_AW  ),
    .BW  ( TCDM_BW  ),
    .UW  ( TCDM_UW  ),
    .IW  ( TCDM_IW  ),
    .EW  ( TCDM_EW  ),
    .EHW ( TCDM_EHW ),
    .FD  ( TCDM_FD  )
  ) tcdm_intf (.clk(clk_i));

  // HWPE-ctrl target interface instance
  hwpe_ctrl_intf_periph #(.ID_WIDTH(1)) target_intf (.clk(clk_i));

  // flatten TCDM (RedMulE is the initiator: it drives req/add/wen/data/be/
  // user/id/r_ready/ecc/ereq/r_eready and receives gnt/r_data/r_valid/
  // r_user/r_id/r_opc/r_ecc/egnt/r_evalid)
  assign tcdm_req            = tcdm_intf.req;
  assign tcdm_add            = tcdm_intf.add;
  assign tcdm_wen            = tcdm_intf.wen;
  assign tcdm_data           = tcdm_intf.data;
  assign tcdm_be             = tcdm_intf.be;
  assign tcdm_user           = tcdm_intf.user;
  assign tcdm_id             = tcdm_intf.id;
  assign tcdm_r_ready        = tcdm_intf.r_ready;
  assign tcdm_ecc            = tcdm_intf.ecc;
  assign tcdm_ereq           = tcdm_intf.ereq;
  assign tcdm_r_eready       = tcdm_intf.r_eready;

  assign tcdm_intf.gnt       = tcdm_gnt;
  assign tcdm_intf.r_valid   = tcdm_r_valid;
  assign tcdm_intf.r_data    = tcdm_r_data;
  assign tcdm_intf.r_user    = tcdm_r_user;
  assign tcdm_intf.r_id      = tcdm_r_id;
  assign tcdm_intf.r_opc     = tcdm_r_opc;
  assign tcdm_intf.r_ecc     = tcdm_r_ecc;
  assign tcdm_intf.egnt      = tcdm_egnt;
  assign tcdm_intf.r_evalid  = tcdm_r_evalid;

  // flatten HWPE-ctrl target
  assign target_intf.req     = target_req;
  assign target_intf.add     = target_add;
  assign target_intf.wen     = target_wen;
  assign target_intf.be      = target_be;
  assign target_intf.data    = target_data;
  assign target_intf.id      = {target_id};

  assign target_gnt          = target_intf.gnt;
  assign target_r_data       = target_intf.r_data;
  assign target_r_valid      = target_intf.r_valid;
  assign target_r_id         = target_intf.r_id[0];

  redmule_mm_wrap #(
    .DataW                   ( DataW                  ),
    .MisalignedAccessSupport ( MisalignedAccessSupport ),
    .EnableReordering        ( EnableReordering       ),
    .FpFormat                ( FpFormat               ),
    .Height                  ( Height                 ),
    .Width                   ( Width                  ),
    .NumPipeRegs             ( NumPipeRegs            ),
    .PipeConfig              ( PipeConfig             ),
    .EccChunkSize            ( EccChunkSize           ),
    .LatchBuffers            ( LatchBuffers           ),
    .FpFmtConfig             ( FpFmtConfig            ),
    .IntFmtConfig            ( IntFmtConfig           ),
    .`HCI_SIZE_PARAM(tcdm)   ( '{DW: TCDM_DW, AW: TCDM_AW, BW: TCDM_BW, UW: TCDM_UW,
                                   IW: TCDM_IW, EW: TCDM_EW, EHW: TCDM_EHW, FD: TCDM_FD} )
  ) i_redmule_mm_wrap (
    .clk_i          ( clk_i         ),
    .rst_ni         ( rst_ni        ),
    .test_mode_i    ( test_mode_i   ),
    .busy_o         ( busy_o        ),
    .evt_o          ( evt_o         ),
    .sync_o         ( sync_o        ),
    .sync_i         ( sync_i        ),
    .tcdm           ( tcdm_intf     ),
    .target         ( target_intf   )
  );

endmodule : redmule_synth_wrap