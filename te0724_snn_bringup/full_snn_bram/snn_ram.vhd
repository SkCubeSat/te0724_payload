library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library xpm;
use xpm.vcomponents.all;

-- All words are read or written as a whole. No asynchronous reads or resets.
entity snn_ram is
  generic (depth, bits : positive);
  port (
    clk, rd, wr : in std_logic;
    addr : in natural range 0 to depth-1;
    din : in std_logic_vector(bits-1 downto 0);
    dout : out std_logic_vector(bits-1 downto 0)
  );
end entity;

architecture rtl of snn_ram is
  function address_bits(n : positive) return positive is
    variable b : positive := 1;
  begin
    while 2**b < n loop b := b+1; end loop;
    return b;
  end function;
  constant aw : positive := address_bits(depth);
  signal address : std_logic_vector(aw-1 downto 0);
  signal enable : std_logic;
  signal write_enable : std_logic_vector(0 downto 0);
begin
  enable <= rd or wr;
  write_enable(0) <= wr;
  address <= std_logic_vector(to_unsigned(addr,aw));
  memory: xpm_memory_spram
    generic map (
      MEMORY_PRIMITIVE => "block",
      MEMORY_SIZE => depth*bits,
      ADDR_WIDTH_A => aw,
      READ_DATA_WIDTH_A => bits,
      WRITE_DATA_WIDTH_A => bits,
      BYTE_WRITE_WIDTH_A => bits,
      READ_LATENCY_A => 1,
      WRITE_MODE_A => "no_change",
      USE_MEM_INIT => 0,
      SIM_ASSERT_CHK => 1
    )
    port map (
      clka => clk, ena => enable, wea => write_enable,
      addra => address, dina => din, douta => dout,
      regcea => '1', rsta => '0', sleep => '0',
      injectdbiterra => '0', injectsbiterra => '0',
      dbiterra => open, sbiterra => open
    );
end architecture;
