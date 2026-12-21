library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.conv2_parameters.all;

-- One synchronous command when valid and ready are high:
-- 00: conv1 bias sweep, 01: RGB event, 10: finish tick and run conv2.
entity conv_pair is
  port(clk, rst, valid : in std_logic;
       op : in std_logic_vector(1 downto 0);
       c : in integer range 0 to 2;
       y, x : in integer range 0 to 3;
       ready, tick_done : out std_logic;
       event_valid : out std_logic;
       event_index : out integer range 0 to 95; -- (y*4+x)*6+c
       write_valid : out std_logic;
       write_addr : out integer range 0 to 95; -- c*16+y*4+x
       write_membrane : out signed(15 downto 0);
       write_fired : out std_logic);
end entity;

architecture rtl of conv_pair is
  type phase_t is (clear_patch, accept_cmd, scan_counts, fetch, commit);
  signal phase : phase_t := clear_patch;
  type mem_t is array(0 to 95) of signed(15 downto 0);
  -- At most one bias and 3*3*3 RGB input events per neuron in one tick.
  type counts_t is array(0 to 95) of natural range 0 to 31;
  signal counts : counts_t;
  signal membrane : mem_t;
  signal addr, src : integer range 0 to 95 := 0;
  signal count_addr : integer range 0 to 95;
  signal start1, bias1, ready1, valid1, fired1 : std_logic;
  signal addr1 : integer range 0 to 95;
  signal old_v, delta, new_v : signed(15 downto 0) := (others=>'0');
  signal spike : std_logic;

  function tap(input_pos, output_pos : natural) return natural is
  begin
    if input_pos=output_pos then return 1;
    elsif input_pos+1=output_pos then return 0;
    elsif output_pos+1=input_pos then return 2;
    else return 3;
    end if;
  end function;
begin
  bias1 <= '1' when op="00" else '0';
  start1 <= valid and ready1 and not rst when phase=accept_cmd and (op="00" or op="01") else '0';
  ready <= ready1 and not rst when phase=accept_cmd else '0';
  first_layer: entity work.conv1_patch port map
    (clk,rst,start1,bias1,c,y,x,ready1,valid1,addr1,open,fired1);
  update2: entity work.if_update port map(old_v,delta,to_signed(256,16),new_v,spike);
  count_addr <= (src mod 6)*16 + src/6;

  process(clk)
    variable ky,kx : natural range 0 to 3;
    variable advance : boolean;
  begin
    if rising_edge(clk) then
      write_valid <= '0';
      event_valid <= '0';
      tick_done <= '0';
      advance := false;
      if rst='1' then
        phase <= clear_patch;
        addr <= 0;
        src <= 0;
      else
        -- ready1 can coincide with the registered final write of conv1.
        -- Capture it even on the edge accepting an end-of-tick command.
        if valid1='1' and fired1='1' then
          counts(addr1) <= counts(addr1)+1;
        end if;
        case phase is
          when clear_patch =>
            counts(addr) <= 0;
            membrane(addr) <= (others=>'0');
            if addr=95 then addr<=0; phase<=accept_cmd;
            else addr<=addr+1; end if;
          when accept_cmd =>
            if valid='1' and ready1='1' and op="10" then
              src<=0;
              phase<=scan_counts;
            end if;
          when scan_counts =>
            if counts(count_addr)>0 then
              counts(count_addr)<=counts(count_addr)-1;
              event_index<=src;
              event_valid<='1';
              addr<=0;
              phase<=fetch;
            elsif src=95 then
              tick_done<='1';
              phase<=accept_cmd;
            else src<=src+1;
            end if;
          when fetch =>
            ky:=tap(src/24,(addr/4) mod 4);
            kx:=tap((src/6) mod 4,addr mod 4);
            if ky<3 and kx<3 then
              old_v<=membrane(addr);
              delta<=to_signed(w2(((addr/16)*6+src mod 6)*9+ky*3+kx),16);
              phase<=commit;
            else advance:=true;
            end if;
          when commit =>
            membrane(addr)<=new_v;
            write_addr<=addr;
            write_membrane<=new_v;
            write_fired<=spike;
            write_valid<='1';
            advance:=true;
            phase<=fetch;
        end case;
        if advance then
          if addr=95 then addr<=0; phase<=scan_counts;
          else addr<=addr+1; end if;
        end if;
      end if;
    end if;
  end process;
end architecture;
