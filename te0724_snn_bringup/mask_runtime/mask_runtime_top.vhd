library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- All ports synchronous to clk. Load validated command bytes while idle.
-- Pulse start after the last write, with command_count in 1..512.
entity mask_runtime_top is
  port (
    clk, rst, load_we, start : in std_logic;
    load_addr : in unsigned(8 downto 0);
    load_data : in std_logic_vector(7 downto 0);
    command_count : in unsigned(9 downto 0);
    busy, done : out std_logic;
    accepted_count : out unsigned(9 downto 0);
    ticks_seen : out unsigned(7 downto 0);
    result_mask : out std_logic_vector(15 downto 0);
    score5 : out std_logic_vector(39 downto 0)
  );
end entity;

architecture rtl of mask_runtime_top is
  type ram_t is array (0 to 511) of std_logic_vector(7 downto 0);
  type state_t is (idle, reset_core, fetch, issue, wait_final_tick);
  signal ram : ram_t;
  signal state : state_t := idle;
  signal index_reg : unsigned(8 downto 0);
  signal count_reg : unsigned(9 downto 0);
  signal cmd : std_logic_vector(7 downto 0) := (others => '0');
  signal core_rst, valid, ready, tick_done : std_logic;
  signal mask : std_logic_vector(15 downto 0);
  signal score : signed(39 downto 0);
begin
  busy <= '0' when state = idle else '1';
  core_rst <= '1' when rst = '1' or state = reset_core else '0';
  valid <= '1' when state = issue and rst = '0' else '0';

  core: entity work.mask_top port map (
    clk => clk, rst => core_rst, valid => valid, ready => ready,
    op => cmd(7 downto 6), c => to_integer(unsigned(cmd(5 downto 4))),
    y => to_integer(unsigned(cmd(3 downto 2))), x => to_integer(unsigned(cmd(1 downto 0))),
    tick_done => tick_done, pixel_select => 5, selected_score => score, mask => mask
  );

  process(clk)
  begin
    if rising_edge(clk) then
      if state = idle and rst = '0' and load_we = '1' then
        ram(to_integer(load_addr)) <= load_data;
      end if;
      if state = fetch then
        cmd <= ram(to_integer(index_reg));
      end if;

      if rst = '1' then
        state <= idle;
        done <= '0';
        ticks_seen <= (others => '0');
        accepted_count <= (others => '0');
        result_mask <= (others => '0');
        score5 <= (others => '0');
      else
        if state /= idle and tick_done = '1' then
          ticks_seen <= ticks_seen + 1;
        end if;
        case state is
          when idle =>
            if start = '1' and command_count > 0 and command_count <= 512 then
              index_reg <= (others => '0');
              accepted_count <= (others => '0');
              ticks_seen <= (others => '0');
              done <= '0';
              count_reg <= command_count;
              state <= reset_core;
            end if;
          when reset_core =>
            state <= fetch;
          when fetch =>
            state <= issue;
          when issue =>
            if ready = '1' then
              accepted_count <= accepted_count + 1;
              if accepted_count + 1 = count_reg then
                state <= wait_final_tick;
              else
                index_reg <= index_reg + 1;
                state <= fetch;
              end if;
            end if;
          when wait_final_tick =>
            if tick_done = '1' then
              result_mask <= mask;
              score5 <= std_logic_vector(score);
              done <= '1';
              state <= idle;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
