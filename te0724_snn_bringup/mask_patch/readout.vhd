library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.head_parameters.all;

entity patch_readout is
  port(clk, rst, write_valid, write_fired : in std_logic;
       write_addr : in integer range 0 to 95;
       pixel_select : in integer range 0 to 15;
       selected_score : out signed(39 downto 0);
       mask : out std_logic_vector(15 downto 0));
end entity;

architecture rtl of patch_readout is
  type score_bank is array(0 to 15) of signed(39 downto 0);
  signal scores : score_bank;
begin
  selected_score <= scores(pixel_select);
  gen_mask: for i in 0 to 15 generate
    mask(i) <= not scores(i)(39);
  end generate;

  process(clk)
    variable channel, pixel : natural;
  begin
    if rising_edge(clk) then
      if rst='1' then
        scores <= (others => (others => '0'));
      elsif write_valid='1' and write_fired='1' then
        channel := write_addr / 16;
        pixel := write_addr mod 16;
        scores(pixel) <= scores(pixel) + to_signed(head(channel),40);
      end if;
    end if;
  end process;
end architecture;
