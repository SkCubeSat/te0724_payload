library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_bridge is end;
architecture sim of tb_bridge is
  signal clk, resetn : std_logic := '0';
  signal ctrl : std_logic_vector(31 downto 0) := (others=>'0');
  signal data : std_logic_vector(31 downto 0);
begin
  clk <= not clk after 5 ns;
  dut: entity work.full_bridge port map(clk,resetn,ctrl,data);
  process
    file vectors:text open read_mode is "gpio.txt";
    variable l:line;
    variable word:std_logic_vector(31 downto 0);
    variable expected:std_logic_vector(39 downto 0);
    variable value:std_logic_vector(7 downto 0);
    procedure put(v:std_logic_vector(31 downto 0)) is
    begin
      ctrl<=v;
      for i in 1 to 6 loop wait until falling_edge(clk); end loop;
    end procedure;
  begin
    wait until falling_edge(clk);
    resetn<='1';
    put(x"00000000");
    assert data=x"53460000" severity failure;
    put(x"F0000000");
    put(x"00000000");
    for i in 0 to 3071 loop
      readline(vectors,l); hread(l,word); put(word);
    end loop;
    put(x"80000000");
    assert data=x"00002400" report "Input count" severity failure;
    put(x"00000000");
    put(x"30000620");
    put(x"00000000");
    wait until data(0)='1' for 10 sec;
    wait until falling_edge(clk);
    assert data=x"53460101" report "Status " & to_hstring(data) severity failure;
    put(x"80000000");
    assert data=x"01802400" report "Byte counts" severity failure;
    put(x"50000000");
    assert unsigned(data)>0 severity failure;
    report "PL cycles " & integer'image(to_integer(unsigned(data)));
    readline(vectors,l); hread(l,expected);
    put(x"60000000");
    assert data=expected(31 downto 0) report "Score low" severity failure;
    put(x"70000000");
    assert data(31 downto 8)=x"00000A" and data(7 downto 0)=expected(39 downto 32)
      report "Ticks or score high" severity failure;
    for i in 0 to 383 loop
      readline(vectors,l); hread(l,value);
      put(x"4000" & std_logic_vector(to_unsigned(i,16)));
      assert data(7 downto 0)=value report "Wrong mask byte " & integer'image(i) severity failure;
    end loop;
    report "PASS bridge frame58: 384 bytes and score[1568]";
    std.env.finish;
    wait;
  end process;
end architecture;
