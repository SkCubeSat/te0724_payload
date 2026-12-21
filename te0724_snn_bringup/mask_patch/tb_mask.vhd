library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_textio.all;
use std.textio.all;

entity tb_mask is end;
architecture sim of tb_mask is
  signal clk,rst,valid,ready,done : std_logic := '0';
  signal op : std_logic_vector(1 downto 0);
  signal c : integer range 0 to 2 := 0;
  signal y,x : integer range 0 to 3 := 0;
  signal sel : integer range 0 to 15 := 0;
  signal score : signed(39 downto 0);
  signal mask : std_logic_vector(15 downto 0);
begin
  clk <= not clk after 5 ns;
  dut: entity work.mask_top port map(clk,rst,valid,op,c,y,x,ready,done,sel,score,mask);
  process
    file commands:text open read_mode is "commands.txt";
    file scores:text open read_mode is "scores.txt";
    variable l : line;
    variable code,ic,iy,ix,bit_expected : integer;
    variable expected : std_logic_vector(39 downto 0);
    variable ticks : natural := 0;
  begin
    rst<='1'; wait for 20 ns; rst<='0';
    while not endfile(commands) loop
      wait until falling_edge(clk);
      while ready/='1' loop wait until falling_edge(clk); end loop;
      readline(commands,l); read(l,code); read(l,ic); read(l,iy); read(l,ix);
      op<=std_logic_vector(to_unsigned(code,2)); c<=ic; y<=iy; x<=ix;
      valid<='1'; wait until rising_edge(clk); valid<='0';
      if code=2 then
        wait until done='1';
        ticks:=ticks+1;
        for i in 0 to 15 loop
          sel<=i; wait for 1 ns;
          readline(scores,l); hread(l,expected); read(l,bit_expected);
          assert std_logic_vector(score)=expected and
            ((bit_expected=1 and mask(i)='1') or (bit_expected=0 and mask(i)='0'))
            report "Mismatch tick " & integer'image(ticks) & " pixel " & integer'image(i) &
              " score (hex) expected " & to_hstring(expected) & " got " & to_hstring(score) &
              " mask expected " & integer'image(bit_expected) & " got " & std_logic'image(mask(i))
            severity failure;
        end loop;
      end if;
    end loop;
    assert ticks>0 and endfile(scores) report "Reference length mismatch" severity failure;
    report "PASS patch_mask ticks=" & integer'image(ticks) &
      " pixels_checked=" & integer'image(16*ticks) & " mask_hex=" & to_hstring(mask);
    std.env.finish;
    wait;
  end process;
  process begin wait for 100 ms; assert false report "Timeout" severity failure; wait; end process;
end architecture;
