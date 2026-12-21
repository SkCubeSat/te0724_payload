library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_patch is end;
architecture sim of tb_patch is
  signal clk, rst, start, bias, ready, valid, fired : std_logic := '0';
  signal c : integer range 0 to 2 := 0;
  signal y,x : integer range 0 to 3 := 0;
  signal addr : integer range 0 to 95;
  signal membrane : signed(15 downto 0);
begin
  dut: entity work.conv1_patch port map(clk,rst,start,bias,c,y,x,ready,valid,addr,membrane,fired);
  clk <= not clk after 5 ns;
  process
    file commands : text open read_mode is "commands.txt";
    file expected : text open read_mode is "expected.txt";
    variable l : line;
    variable mode, ic, iy, ix, count, n, want_addr, want_v, want_s : integer;
    variable row : integer := 0;
    variable edits : integer := 0;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end;
  begin
    rst <= '1'; cycle; rst <= '0';
    for k in 1 to 96 loop
      cycle;
      assert valid='0' report "Unexpected reset write on trace" severity failure;
    end loop;
    assert ready='1' report "RAM clear timeout" severity failure;
    while not endfile(commands) loop
      row := row + 1;
      readline(commands,l);
      read(l,mode); read(l,ic); read(l,iy); read(l,ix); read(l,count);
      if mode=1 then bias <= '1'; else bias <= '0'; end if;
      c <= ic; y <= iy; x <= ix;
      start <= '1'; cycle; start <= '0';
      assert ready='0' report "Command was not accepted" severity failure;
      n := 0;
      for k in 1 to 200 loop
        cycle;
        if valid='1' then
          assert n<count report "Extra write in command " & integer'image(row) severity failure;
          readline(expected,l);
          read(l,want_addr); read(l,want_v); read(l,want_s);
          assert addr=want_addr and to_integer(membrane)=want_v and
            ((fired='1' and want_s=1) or (fired='0' and want_s=0))
            report "Mismatch command " & integer'image(row) & " expected row " &
              integer'image(edits+1) & " expected addr/value/fire " & integer'image(want_addr) &
              "/" & integer'image(want_v) & "/" & integer'image(want_s) &
              " got " & integer'image(addr) & "/" & integer'image(to_integer(membrane)) &
              "/" & std_logic'image(fired) severity failure;
          n := n + 1;
          edits := edits + 1;
        end if;
        exit when ready='1';
      end loop;
      assert ready='1' and n=count report "Timeout or missing writes in command " &
        integer'image(row) severity failure;
    end loop;
    assert row>0 and endfile(expected) report "Trace length mismatch" severity failure;
    report "PASS writes=" & integer'image(edits) & " commands=" & integer'image(row);
    std.env.finish;
    wait;
  end process;
end architecture;
