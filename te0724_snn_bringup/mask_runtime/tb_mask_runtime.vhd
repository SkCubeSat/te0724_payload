library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_mask_runtime is end;
architecture sim of tb_mask_runtime is
  signal clk, rst, we, start, busy, done : std_logic := '0';
  signal addr : unsigned(8 downto 0) := (others => '0');
  signal data : std_logic_vector(7 downto 0) := (others => '0');
  signal count, accepted : unsigned(9 downto 0) := (others => '0');
  signal ticks : unsigned(7 downto 0);
  signal mask : std_logic_vector(15 downto 0);
  signal score5 : std_logic_vector(39 downto 0);
begin
  clk <= not clk after 5 ns;
  dut: entity work.mask_runtime_top port map (
    clk => clk, rst => rst, load_we => we, start => start, load_addr => addr,
    load_data => data, command_count => count, busy => busy, done => done,
    accepted_count => accepted, ticks_seen => ticks, result_mask => mask, score5 => score5
  );
  process
    procedure replay(tag : string) is
      file cmds : text open read_mode is tag & "_commands.txt";
      file scores : text open read_mode is tag & "_scores.txt";
      variable row : line;
      variable op, c, y, x, label_bit : integer;
      variable n, ends_seen : natural := 0;
      variable in_tick : boolean := false;
      variable s, expected5 : std_logic_vector(39 downto 0);
      variable expected_mask : std_logic_vector(15 downto 0);
    begin
      while not endfile(cmds) loop
        readline(cmds,row);
        read(row,op); read(row,c); read(row,y); read(row,x);
        assert n < 512 and op >= 0 and op <= 2 and c >= 0 and c <= 2 and
               y >= 0 and y <= 3 and x >= 0 and x <= 3 report "Invalid command in " & tag severity failure;
        assert (op = 0) /= in_tick report "Invalid tick boundary" severity failure;
        in_tick := op /= 2;
        if op = 2 then ends_seen := ends_seen + 1; end if;
        wait until falling_edge(clk);
        addr <= to_unsigned(n,addr'length);
        data <= std_logic_vector(to_unsigned(64*op + 16*c + 4*y + x,8));
        we <= '1';
        n := n + 1;
      end loop;
      assert ends_seen = 10 and not in_tick report "Expected ten complete ticks" severity failure;
      for t in 1 to ends_seen loop
        for i in 0 to 15 loop
          readline(scores,row); hread(row,s); read(row,label_bit);
          assert label_bit = 0 or label_bit = 1 severity failure;
          if label_bit = 1 then expected_mask(i) := '1'; else expected_mask(i) := '0'; end if;
          if i = 5 then expected5 := s; end if;
        end loop;
      end loop;
      assert endfile(scores) severity failure;
      if tag = "A" then
        assert n = 86 and expected_mask = x"0000" and expected5 = x"FFFFFFFB8C"
          report "A is not the verified frame 58 crop" severity failure;
      else
        assert expected_mask /= x"0000" and expected_mask /= x"FFFF"
          report "B needs a mixed mask" severity failure;
      end if;
      wait until falling_edge(clk);
      we <= '0'; start <= '1'; count <= to_unsigned(n,count'length);
      wait until falling_edge(clk);
      start <= '0';
      assert busy = '1' and done = '0' report "Start was not accepted" severity failure;
      wait until done = '1' for 100 ms;
      wait for 1 ns;
      report tag & " commands=" & integer'image(to_integer(accepted)) &
        " ticks=" & integer'image(to_integer(ticks)) & " mask=" & to_hstring(mask) &
        " score5=" & to_hstring(score5);
      assert done = '1' and busy = '0' and accepted = n and ticks = ends_seen and
        mask = expected_mask and score5 = expected5
        report tag & " expected commands=" & integer'image(n) & " mask=" &
          to_hstring(expected_mask) & " score5=" & to_hstring(expected5) severity failure;
    end procedure;
  begin
    rst <= '1';
    wait until falling_edge(clk);
    rst <= '0';
    replay("A");
    replay("B");
    replay("A");
    report "PASS runtime A-B-A";
    std.env.finish;
    wait;
  end process;
end architecture;
