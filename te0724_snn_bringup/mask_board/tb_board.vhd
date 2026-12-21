library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
entity tb_board is end;
architecture sim of tb_board is
  signal clk,rst,run_level,done : std_logic := '0';
  signal ticks : std_logic_vector(7 downto 0);
  signal mask : std_logic_vector(15 downto 0);
  signal score5 : std_logic_vector(39 downto 0);
begin
  clk <= not clk after 5 ns;
  dut: entity work.mask_board_top port map(clk,rst,run_level,done,ticks,mask,score5);
  process
    file f:text open read_mode is "scores.txt";
    variable l:line;
    variable score,expected5:std_logic_vector(39 downto 0);
    variable expected_mask:std_logic_vector(15 downto 0);
    variable bitval,n:integer:=0;
  begin
    while not endfile(f) loop
      for i in 0 to 15 loop
        readline(f,l); hread(l,score); read(l,bitval);
        if i=5 then expected5:=score; end if;
        if bitval=1 then expected_mask(i):='1'; else expected_mask(i):='0'; end if;
      end loop;
      n:=n+1;
    end loop;
    for trial in 1 to 2 loop
      rst<='1'; run_level<='0'; wait for 30 ns; rst<='0';
      wait for 20 ns; run_level<='1';
      wait until done='1' for 100 ms;
      wait for 1 ns;
      assert done='1' and unsigned(ticks)=n and mask=expected_mask and score5=expected5
        report "Mismatch done/ticks/mask/score5: " & std_logic'image(done) & "/" &
          to_hstring(ticks) & "/" & to_hstring(mask) & "/" & to_hstring(score5) severity failure;
    end loop;
    report "PASS board replay mask=" & to_hstring(mask) & " score5=" & to_hstring(score5);
    std.env.finish;
    wait;
  end process;
end architecture;
