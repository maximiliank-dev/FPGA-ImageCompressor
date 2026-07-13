-- =============================================================================
--  AXI4-Stream interface package (VHDL-2019)
--
--  Defines a single record type for the internal lightweight AXI4-Stream subset
--  (pixel-data path — see the internal stream interface spec) together with
--  VHDL-2019 *mode views* that assign a direction to every record element.
--
--  A mode view lets one record type serve both ends of a link:
--    * the producer connects its port as `v_axis_master` (drives payload, reads
--      back-pressure),
--    * the consumer connects its port as `v_axis_slave`  (reads payload, drives
--      `tready`),
--  so `tready` automatically flows opposite to the payload without needing a
--  second record or a manual signal split.
--
--  The record elements are left *unconstrained*; the concrete TDATA/TID/TDEST/
--  TUSER widths are fixed where a port or signal of the type is declared. This
--  keeps the interface reusable across every module width.
--
--  Requires VHDL-2019 (mode views). Analyze with:  ghdl -a --std=19 ...
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;

package axi_stream_pkg is

    -- One record for the whole bus. Element subtypes are unconstrained so the
    -- same type covers any payload/sideband width.
    type t_axi_stream is record
        tdata  : std_logic_vector;  -- payload (one or more pixels / bytes)
        tvalid : std_logic;         -- producer: tdata is valid this cycle
        tready : std_logic;         -- consumer: able to accept a transfer
        tlast  : std_logic;         -- end-of-frame marker (last pixel)
        tid    : std_logic_vector;  -- stream identifier
        tdest  : std_logic_vector;  -- routing / destination
        tuser  : std_logic_vector;  -- sideband (e.g. start-of-frame)
    end record t_axi_stream;

    -- Producer (master) side: drives everything except tready.
    view v_axis_master of t_axi_stream is
        tdata  : out;
        tvalid : out;
        tready : in;
        tlast  : out;
        tid    : out;
        tdest  : out;
        tuser  : out;
    end view v_axis_master;

    -- Consumer (slave) side: the exact converse of the master view. Using
    -- 'converse guarantees the two views can never drift out of sync.
    alias v_axis_slave is v_axis_master'converse;

end package axi_stream_pkg;
