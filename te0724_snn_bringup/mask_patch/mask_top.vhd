library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mask_top is
  port(clk, rst, valid : in std_logic;
       op : in std_logic_vector(1 downto 0);
       c : in integer range 0 to 2;
       y,x : in integer range 0 to 3;
       ready, tick_done : out std_logic;
       pixel_select : in integer range 0 to 15;
       selected_score : out signed(39 downto 0);
       mask : out std_logic_vector(15 downto 0));
end entity;

architecture rtl of mask_top is
  signal wr, fire : std_logic;
  signal addr : integer range 0 to 95;
begin
  layers: entity work.conv_pair port map(
    clk=>clk, rst=>rst, valid=>valid, op=>op, c=>c, y=>y, x=>x,
    ready=>ready, tick_done=>tick_done, event_valid=>open, event_index=>open,
    write_valid=>wr, write_addr=>addr, write_membrane=>open, write_fired=>fire);
  output_layer: entity work.patch_readout port map(
    clk=>clk, rst=>rst, write_valid=>wr, write_fired=>fire, write_addr=>addr,
    pixel_select=>pixel_select, selected_score=>selected_score, mask=>mask);
end architecture;
