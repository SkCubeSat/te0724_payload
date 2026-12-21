library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_conv_pair is end entity;
architecture sim of tb_conv_pair is
  signal clk,rst,valid,ready,done,ev,wr,fired : std_logic := '0';
  signal op : std_logic_vector(1 downto 0);
  signal c : integer range 0 to 2 := 0;
  signal y,x : integer range 0 to 3 := 0;
  signal src,addr : integer range 0 to 95;
  signal v : signed(15 downto 0);
  signal finished : boolean := false;
begin
  clk <= not clk after 5 ns;
  dut: entity work.conv_pair port map(clk,rst,valid,op,c,y,x,ready,done,ev,src,wr,addr,v,fired);

  process
    file commands:text open read_mode is "commands.txt";
    variable l:line;
    variable code,ic,iy,ix:integer;
  begin
    rst<='1'; wait for 20 ns; rst<='0';
    while not endfile(commands) loop
      wait until falling_edge(clk);
      while ready/='1' loop wait until falling_edge(clk); end loop;
      readline(commands,l); read(l,code); read(l,ic); read(l,iy); read(l,ix);
      op<=std_logic_vector(to_unsigned(code,2)); c<=ic; y<=iy; x<=ix;
      valid<='1'; wait until rising_edge(clk); valid<='0';
    end loop;
    wait until done='1';
    wait until falling_edge(clk);
    finished<=true;
    wait;
  end process;

  process
    file expected:text open read_mode is "trace.txt";
    variable l:line;
    variable kind,index,want_v,want_f,observed_kind,observed_index,observed_v,observed_f:integer;
    variable ticks,events,writes,rows:integer:=0;
  begin
    wait until falling_edge(clk);
    observed_kind:=0; observed_index:=0; observed_v:=0; observed_f:=0;
    if ev='1' then
      observed_kind:=1; observed_index:=src; events:=events+1;
    elsif wr='1' then
      observed_kind:=2; observed_index:=addr; observed_v:=to_integer(v);
      if fired='1' then observed_f:=1; end if;
      writes:=writes+1;
    elsif done='1' then
      observed_kind:=3; ticks:=ticks+1;
    end if;
    if observed_kind/=0 then
      rows:=rows+1;
      assert not endfile(expected) report "Extra trace row" severity failure;
      readline(expected,l); read(l,kind); read(l,index); read(l,want_v); read(l,want_f);
      assert kind=observed_kind and index=observed_index and want_v=observed_v and want_f=observed_f
        report "Mismatch at trace.txt line " & integer'image(rows) &
          " observed kind/index/value/fire " & integer'image(observed_kind) & "/" &
          integer'image(observed_index) & "/" & integer'image(observed_v) & "/" &
          integer'image(observed_f) severity failure;
    end if;
    if finished then
      assert endfile(expected) and ticks>0 report "Incomplete trace" severity failure;
      report "PASS conv_pair ticks=" & integer'image(ticks) & " events=" &
        integer'image(events) & " writes=" & integer'image(writes);
      std.env.finish;
    end if;
  end process;
  process begin wait for 100 ms; assert false report "Timeout" severity failure; wait; end process;
end architecture;
