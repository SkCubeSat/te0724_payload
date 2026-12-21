library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.mask_commands.all;

entity mask_board_top is
  port(clk, rst, run_level : in std_logic;
       done : out std_logic;
       ticks_seen : out std_logic_vector(7 downto 0);
       result_mask : out std_logic_vector(15 downto 0);
       score5 : out std_logic_vector(39 downto 0));
end entity;

architecture rtl of mask_board_top is
  type phase_t is (idle, issue, await_last_tick, finished);
  signal phase : phase_t := idle;
  signal idx : natural range rom'range := rom'low;
  signal cmd : std_logic_vector(7 downto 0);
  signal prev_run, valid, ready, tick_done : std_logic;
  signal tick_count : unsigned(7 downto 0);
  signal c : integer range 0 to 2;
  signal y,x : integer range 0 to 3;
  signal score : signed(39 downto 0);
  signal mask : std_logic_vector(15 downto 0);
begin
  cmd <= rom(idx);
  c <= to_integer(unsigned(cmd(5 downto 4)));
  y <= to_integer(unsigned(cmd(3 downto 2)));
  x <= to_integer(unsigned(cmd(1 downto 0)));
  valid <= '1' when phase=issue and rst='0' else '0';
  done <= '1' when phase=finished else '0';
  ticks_seen <= std_logic_vector(tick_count);
  dut: entity work.mask_top port map(clk=>clk,rst=>rst,valid=>valid,op=>cmd(7 downto 6),
    c=>c,y=>y,x=>x,ready=>ready,tick_done=>tick_done,pixel_select=>5,selected_score=>score,mask=>mask);
  process(clk)
  begin
    if rising_edge(clk) then
      prev_run <= run_level;
      if rst='1' then
        phase<=idle; idx<=rom'low; tick_count<=(others=>'0');
        result_mask<=(others=>'0'); score5<=(others=>'0');
      else
        if tick_done='1' then tick_count<=tick_count+1; end if;
        case phase is
          when idle =>
            if run_level='1' and prev_run='0' then phase<=issue; end if;
          when issue =>
            if ready='1' then
              if idx=rom'high then phase<=await_last_tick;
              else idx<=idx+1; end if;
            end if;
          when await_last_tick =>
            if tick_done='1' then
              result_mask<=mask; score5<=std_logic_vector(score); phase<=finished;
            end if;
          when finished => null;
        end case;
      end if;
    end if;
  end process;
end architecture;
