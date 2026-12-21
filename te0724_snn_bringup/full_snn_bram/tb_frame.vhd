library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_frame is
  generic (width : positive := 64; height : positive := 48);
end entity;

architecture sim of tb_frame is
  constant pixels : positive := width*height;
  signal clk, rst, we, start, busy, done, sv, bv : std_logic := '0';
  signal addr : natural range 0 to 3*pixels-1 := 0;
  signal data : unsigned(7 downto 0);
  signal score : signed(39 downto 0);
  signal octet : std_logic_vector(7 downto 0);
  signal ticks : natural range 0 to 10;
  signal writes : natural range 0 to pixels*3*10*54;
begin
  clk <= not clk after 5 ns;
  dut: entity work.frame_engine generic map(width,height)
    port map(clk,rst,we,start,addr,data,busy,done,sv,bv,score,octet,ticks,writes);
  process
    file inputs : text open read_mode is "vectors.txt";
    file outputs : text open write_mode is "actual.txt";
    variable l : line;
    variable jobs, expected_writes, value, scores_seen, bytes_seen, last_tick : integer;
    variable expected : std_logic_vector(39 downto 0);
  begin
    rst<='1'; wait until falling_edge(clk); rst<='0';
    readline(inputs,l); read(l,jobs);
    for job in 1 to jobs loop
      readline(inputs,l); read(l,expected_writes);
      for i in 0 to pixels*3-1 loop
        readline(inputs,l); read(l,value);
        addr<=i; data<=to_unsigned(value,8); we<='1';
        wait until falling_edge(clk);
      end loop;
      we<='0'; start<='1'; wait until falling_edge(clk); start<='0';
      assert busy='1' and done='0' report "Start failed" severity failure;
      scores_seen:=0; bytes_seen:=0; last_tick:=0;
      while done/='1' loop
        wait until falling_edge(clk);
        if ticks/=last_tick then
          report "Job " & integer'image(job) & " completed tick " & integer'image(ticks);
          last_tick:=ticks;
        end if;
        if sv='1' then
          readline(inputs,l); hread(l,expected);
          assert std_logic_vector(score)=expected
            report "Job " & integer'image(job) & " row=" & integer'image(scores_seen/width) &
              " col=" & integer'image(scores_seen mod width) & " expected=" & to_hstring(expected) &
              " got=" & to_hstring(score) severity failure;
          scores_seen:=scores_seen+1;
        end if;
        if bv='1' then
          deallocate(l);
          write(l, to_hstring(octet));
          writeline(outputs,l);
          bytes_seen:=bytes_seen+1;
        end if;
      end loop;
      assert scores_seen=pixels and bytes_seen=pixels/8 and ticks=10 and busy='0'
        report "Incorrect output length, busy or tick count" severity failure;
      assert writes=expected_writes report "RGB writes: expected " & integer'image(expected_writes) &
        " got " & integer'image(writes) severity failure;
      report "PASS job " & integer'image(job) & " scores=" & integer'image(scores_seen) &
        " bytes=" & integer'image(bytes_seen) & " RGB writes=" & integer'image(writes);
    end loop;
    assert endfile(inputs) severity failure;
    file_close(outputs);
    report "PASS RTL score checks";
    std.env.finish;
    wait;
  end process;
  process begin wait for 10 sec; assert false report "Frame timeout" severity failure; wait; end process;
end architecture;
