library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.parameters.all;

entity conv1_patch is
  port (clk, rst, start, bias_mode : in std_logic;
        event_c : in integer range 0 to 2;
        event_y, event_x : in integer range 0 to 3;
        ready, write_valid : out std_logic;
        write_addr : out integer range 0 to 95;
        write_membrane : out signed(15 downto 0);
        write_fired : out std_logic);
end entity;

architecture rtl of conv1_patch is
  type ram_type is array(0 to 95) of signed(15 downto 0);
  signal ram : ram_type;
  type phase_type is (clear_ram, idle, fetch, commit);
  signal phase : phase_type := clear_ram;
  signal addr : integer range 0 to 95 := 0;
  signal bias : std_logic;
  signal ic : integer range 0 to 2;
  signal iy, ix : integer range 0 to 3;
  signal old_v, delta : signed(15 downto 0) := (others => '0');
  signal next_v : signed(15 downto 0);
  signal spike : std_logic;
  signal dbg_old_v : signed(15 downto 0);
  signal dbg_delta : signed(15 downto 0);
  signal fetched_weight_idx : integer range 0 to 161;
  signal dbg_weight_idx     : std_logic_vector(7 downto 0);
  
  attribute mark_debug : string;
  attribute mark_debug of dbg_weight_idx : signal is "true";
  attribute mark_debug of dbg_old_v : signal is "true";
  attribute mark_debug of dbg_delta : signal is "true";
  -- Return the kernel tap for one axis. 3 means outside the 3x3 kernel.
  function kernel_tap(input_pos, output_pos : natural) return natural is
  begin
      if input_pos = output_pos then
          return 1;
      elsif input_pos + 1 = output_pos then
          return 0;
      elsif output_pos + 1 = input_pos then
          return 2;
      else
          return 3;
      end if;
  end function;
begin
  core: entity work.if_update port map(old_v, delta, to_signed(256,16), next_v, spike);
  ready <= '1' when phase = idle else '0';

  process(clk)
    variable oc, ky, kx : integer;
    variable advance : boolean;
    variable weight_idx : integer range 0 to 161;
  begin
    if rising_edge(clk) then
      write_valid <= '0';
      advance := false;
      if rst = '1' then
        addr <= 0;
        phase <= clear_ram;
      else
        case phase is
          when clear_ram =>
            ram(addr) <= (others => '0');
            advance := true;
          when idle =>
            if start = '1' then
              bias <= bias_mode;
              ic <= event_c;
              iy <= event_y;
              ix <= event_x;
              phase <= fetch;
            end if;
          when fetch =>
            oc := addr / 16;
            ky := kernel_tap(iy, (addr / 4) mod 4);
            kx := kernel_tap(ix, addr mod 4);
            if bias = '1' then
              delta <= to_signed(biases(oc),16);
            elsif ky >= 0 and ky < 3 and kx >= 0 and kx < 3 then
              weight_idx := ((oc * 3 + ic) * 3 + ky) * 3 + kx;
              fetched_weight_idx <= weight_idx;
              delta <= to_signed(weights(weight_idx), 16);
            else
              advance := true;
            end if;
            if not advance then
              old_v <= ram(addr);
              phase <= commit;
            end if;
          when commit =>
            ram(addr) <= next_v;
            write_valid <= '1';
            write_addr <= addr;
            write_membrane <= next_v;
            dbg_old_v <= old_v;
            dbg_delta <= delta;
            dbg_weight_idx <= std_logic_vector(to_unsigned(fetched_weight_idx, 8));
            write_fired <= spike;
            phase <= fetch;
            advance := true;
        end case;
        if advance then
          if addr = 95 then
            addr <= 0;
            phase <= idle;
          else
            addr <= addr + 1;
          end if;
        end if;
      end if;
    end if;
  end process;
end architecture;
