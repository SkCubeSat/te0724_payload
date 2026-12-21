library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ps_mask_bridge is
  port (clk, resetn : in std_logic;
        control : in std_logic_vector(31 downto 0);
        readback : out std_logic_vector(31 downto 0));
end entity;

architecture rtl of ps_mask_bridge is
  signal prev_go, start, rst, busy, done : std_logic;
  signal job : unsigned(7 downto 0);
  signal accepted : unsigned(9 downto 0);
  signal ticks : unsigned(7 downto 0);
  signal mask : std_logic_vector(15 downto 0);
  signal score : std_logic_vector(39 downto 0);
begin
  rst <= not resetn;
  start <= control(31) and not prev_go;
  process(clk)
  begin
    if rising_edge(clk) then
      if resetn = '0' then
        prev_go <= '0';
        job <= (others => '0');
      else
        prev_go <= control(31);
        if start = '1' and busy = '0' and unsigned(control(26 downto 17)) > 0
           and unsigned(control(26 downto 17)) <= 512 then
          job <= job + 1;
        end if;
      end if;
    end if;
  end process;
  dut: entity work.mask_runtime_top port map (
    clk => clk, rst => rst, start => start, load_we => control(27),
    load_addr => unsigned(control(16 downto 8)), load_data => control(7 downto 0),
    command_count => unsigned(control(26 downto 17)), accepted_count => accepted,
    busy => busy, done => done, ticks_seen => ticks, result_mask => mask, score5 => score);
  with control(29 downto 28) select readback <=
    x"534E" & std_logic_vector(job) & "000000" & busy & done when "00",
    "000000" & std_logic_vector(accepted) & mask when "01",
    score(31 downto 0) when "10",
    x"0000" & std_logic_vector(ticks) & score(39 downto 32) when others;
end architecture;
