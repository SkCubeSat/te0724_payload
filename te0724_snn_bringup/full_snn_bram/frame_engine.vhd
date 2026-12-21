library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.parameters.all;
use work.conv2_parameters.all;
use work.head_parameters.all;

-- 4x4 regression or 64x48 full frame. RGB bytes are loaded in HWC order.
-- Stream scores and packed bytes on completion, one score per clock.
entity frame_engine is
  generic (width : positive := 64; height : positive := 48);
  port (
    clk, rst, load_we, start : in std_logic;
    load_addr : in natural range 0 to width*height*3-1;
    load_data : in unsigned(7 downto 0);
    busy, done : out std_logic;
    score_valid, byte_valid : out std_logic;
    score_out : out signed(39 downto 0);
    mask_byte : out std_logic_vector(7 downto 0);
    ticks_done : out natural range 0 to 10;
    rgb_writes : out natural range 0 to width*height*3*10*54
  );
end entity;

architecture rtl of frame_engine is
  constant pixels : positive := width*height;
  constant neurons : positive := pixels*6;
  signal img_rd, img_wr, v1_rd, v1_wr, v2_rd, v2_wr : std_logic;
  signal count_rd, count_wr, score_rd, score_wr : std_logic;
  signal image_out : std_logic_vector(7 downto 0);
  signal mem_in, m1_out, m2_out : std_logic_vector(15 downto 0);
  signal count_in, count_out : std_logic_vector(4 downto 0);
  signal score_in, score_data : std_logic_vector(39 downto 0);
  signal increment : unsigned(4 downto 0);

  -- Constant lookup avoids a divider in the pixel loop.
  type rates is array(0 to 255) of std_logic_vector(0 to 9);
  function make_rates return rates is
    variable table : rates := (others => (others => '0'));
  begin
    for p in 0 to 255 loop
      for t in 0 to 9 loop
        if ((t+1)*p)/255 > (t*p)/255 then table(p)(t) := '1'; end if;
      end loop;
    end loop;
    return table;
  end function;
  constant rate : rates := make_rates;
  type phase_t is (idle, clearing, bias_read, bias_write, source_read, source_test,
                   tap_address, tap_read, tap_write, advance_tap, advance_source,
                   drain, finish);
  signal phase : phase_t := idle;
  signal first : boolean := true;
  signal src, dst, sweep : natural range 0 to neurons-1 := 0;
  signal pixel : natural range 0 to pixels-1 := 0;
  signal tick : natural range 0 to 9 := 0;
  signal repeat_left : natural range 0 to 31 := 0;
  signal tap : natural range 0 to 8 := 0;
  signal oc : natural range 0 to 5 := 0;
  signal rgb_q : unsigned(7 downto 0);
  signal m1, m2, delta, old_v, new_v : signed(15 downto 0);
  signal count_q : unsigned(4 downto 0);
  signal score_q : signed(39 downto 0);
  signal fire : std_logic;
  signal packed : std_logic_vector(7 downto 0);
  signal read_addr : natural range 0 to neurons-1;
  signal score_addr : natural range 0 to pixels-1;
  signal image_addr : natural range 0 to pixels*3-1;
  signal drain_index : natural range 0 to pixels := 0;
begin
  assert pixels mod 8 = 0 report "Expected a whole number of mask bytes" severity failure;
  busy <= '0' when phase=idle else '1';
  old_v <= m1 when first else m2;
  neuron: entity work.if_update port map(old_v, delta, to_signed(256,16), new_v, fire);

  -- The controller schedules reads and commits on separate clocks.
  -- Bias and clear use sweep. Conv2 consumes counts in HWC source order.
  read_addr <= sweep when phase=clearing or phase=bias_read or phase=bias_write else
               src when phase=source_read else dst;
  score_addr <= sweep when phase=clearing and sweep<pixels else
                drain_index when phase=drain and drain_index<pixels else pixel;
  image_addr <= load_addr when phase=idle else src when src<pixels*3 else 0;

  img_wr <= load_we when phase=idle and rst='0' else '0';
  img_rd <= '1' when phase=source_read and first else '0';
  v1_rd <= '1' when phase=bias_read or (phase=tap_read and first) else '0';
  v2_rd <= '1' when phase=tap_read and not first else '0';
  v1_wr <= '1' when phase=clearing or phase=bias_write or (phase=tap_write and first) else '0';
  v2_wr <= '1' when phase=clearing or (phase=tap_write and not first) else '0';
  count_rd <= '1' when (phase=tap_read and first) or (phase=source_read and not first) else '0';
  count_wr <= '1' when phase=bias_write or (phase=tap_write and first) else '0';
  score_rd <= '1' when (phase=tap_read and not first) or
                       (phase=drain and drain_index<pixels) else '0';
  score_wr <= '1' when (phase=clearing and sweep<pixels) or
                       (phase=tap_write and not first and fire='1') else '0';

  mem_in <= (others=>'0') when phase=clearing else std_logic_vector(new_v);
  increment <= (0=>fire, others=>'0');
  -- Every bias write replaces the previous tick's count, including bias spikes.
  count_in <= std_logic_vector(increment) when phase=bias_write else
              std_logic_vector(count_q + increment);
  score_in <= (others=>'0') when phase=clearing else
              std_logic_vector(score_q + to_signed(head(oc),40));

  image_store: entity work.snn_ram generic map(pixels*3,8)
    port map(clk,img_rd,img_wr,image_addr,std_logic_vector(load_data),image_out);
  layer1_store: entity work.snn_ram generic map(neurons,16)
    port map(clk,v1_rd,v1_wr,read_addr,mem_in,m1_out);
  layer2_store: entity work.snn_ram generic map(neurons,16)
    port map(clk,v2_rd,v2_wr,read_addr,mem_in,m2_out);
  spike_store: entity work.snn_ram generic map(neurons,5)
    port map(clk,count_rd,count_wr,read_addr,count_in,count_out);
  score_store: entity work.snn_ram generic map(pixels,40)
    port map(clk,score_rd,score_wr,score_addr,score_in,score_data);

  rgb_q <= unsigned(image_out);
  m1 <= signed(m1_out);
  m2 <= signed(m2_out);
  count_q <= unsigned(count_out);
  score_q <= signed(score_data);

  process(clk)
    variable channels, position, channel : natural;
    variable oy, ox : integer;
    variable bit_value : std_logic;
  begin
    if rising_edge(clk) then
      score_valid <= '0';
      byte_valid <= '0';
      if rst='1' then
        phase <= idle;
        done <= '0';
        ticks_done <= 0;
        rgb_writes <= 0;
      else
        if first then channels := 3; else channels := 6; end if;
        -- Both source streams are ordered by row, column, then channel.
        if first then
          position := src / 3;
          channel := src mod 3;
        else
          position := src / 6;
          channel := src mod 6;
        end if;
        case phase is
          when idle =>
            if start='1' then
              done <= '0';
              tick <= 0;
              ticks_done <= 0;
              rgb_writes <= 0;
              sweep <= 0;
              first <= true;
              phase <= clearing;
            end if;
          when clearing =>
            if sweep=neurons-1 then sweep<=0; phase<=bias_read;
            else sweep<=sweep+1; end if;
          when bias_read =>
            delta <= to_signed(biases(sweep mod 6),16);
            phase <= bias_write;
          when bias_write =>
            if sweep=neurons-1 then src<=0; phase<=source_read;
            else sweep<=sweep+1; phase<=bias_read; end if;
          when source_read =>
            phase <= source_test;
          when source_test =>
            tap <= 0;
            oc <= 0;
            if first then
              repeat_left <= 0;
              if rate(to_integer(rgb_q))(tick)='1' then phase<=tap_address;
              else phase<=advance_source; end if;
            elsif count_q/=0 then
              repeat_left <= to_integer(count_q)-1;
              phase <= tap_address;
            else
              phase <= advance_source;
            end if;
          when tap_address =>
            -- Cross-correlation: destination = source + 1 - kernel index.
            oy := position/width + 1 - tap/3;
            ox := position mod width + 1 - tap mod 3;
            if oy>=0 and oy<height and ox>=0 and ox<width then
              pixel <= oy*width+ox;
              dst <= (oy*width+ox)*6+oc;
              if first then delta <= to_signed(weights((oc*3+channel)*9+tap),16);
              else delta <= to_signed(w2((oc*6+channel)*9+tap),16); end if;
              phase <= tap_read;
            else
              phase <= advance_tap;
            end if;
          when tap_read =>
            phase <= tap_write;
          when tap_write =>
            if first then rgb_writes <= rgb_writes + 1; end if;
            phase <= advance_tap;
          when advance_tap =>
            phase <= tap_address;
            if tap<8 then tap<=tap+1;
            else
              tap <= 0;
              if oc<5 then oc<=oc+1;
              elsif repeat_left>0 then oc<=0; repeat_left<=repeat_left-1;
              else phase<=advance_source; end if;
            end if;
          when advance_source =>
            if src<pixels*channels-1 then
              src<=src+1;
              phase<=source_read;
            elsif first then
              src<=0;
              first<=false;
              phase<=source_read;
            else
              ticks_done<=tick+1;
              if tick<9 then
                tick<=tick+1;
                first<=true;
                sweep<=0;
                phase<=bias_read;
              else
                drain_index<=0;
                packed<=(others=>'0');
                phase<=drain;
              end if;
            end if;
          when drain =>
            -- The RAM result belongs to the previous drain address.
            if drain_index>0 then
              score_valid <= '1';
              score_out <= score_q;
              bit_value := not score_q(39);
              packed <= bit_value & packed(7 downto 1);
              if drain_index mod 8=0 then
                mask_byte <= bit_value & packed(7 downto 1);
                byte_valid <= '1';
              end if;
            end if;
            if drain_index=pixels then phase<=finish;
            else drain_index<=drain_index+1; end if;
          when finish =>
            done<='1';
            phase<=idle;
        end case;
      end if;
    end if;
  end process;
end architecture;
