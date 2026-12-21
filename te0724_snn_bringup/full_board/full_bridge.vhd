library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Same clock as snn_gpio. Hold each load word for at least four clock edges.
entity full_bridge is
  port(clk, resetn : in std_logic;
       control : in std_logic_vector(31 downto 0);
       readback : out std_logic_vector(31 downto 0));
end entity;

architecture rtl of full_bridge is
  signal op, prev : std_logic_vector(3 downto 0);
  signal rst, busy, done, start, we, sv, bv, fault : std_logic;
  signal ticks : natural range 0 to 10;
  signal job : unsigned(7 downto 0);
  signal cycles : unsigned(31 downto 0);
  signal pos : natural range 0 to 9216;
  signal address : natural range 0 to 9215;
  signal pending : natural range 0 to 3;
  signal rgb : unsigned(23 downto 0);
  signal selected : natural range 0 to 3071;
  signal score_count : natural range 0 to 3072;
  signal byte_count : natural range 0 to 384;
  signal score, held_score : signed(39 downto 0);
  signal octet : std_logic_vector(7 downto 0);
  type mask_array is array(0 to 383) of std_logic_vector(7 downto 0);
  signal result : mask_array;
  signal result_q : std_logic_vector(7 downto 0);
  signal index_reg : natural range 0 to 511;
begin
  rst <= not resetn;
  op <= control(31 downto 28);
  index_reg <= to_integer(unsigned(control(8 downto 0)));
  address <= pos when pos < 9216 else 0;
  we <= '1' when pending>0 and pos<9216 else '0';
  start <= '1' when op=x"3" and prev/=op and pos=9216 and pending=0 and
                    busy='0' and fault='0' and unsigned(control(11 downto 0))<3072 else '0';

  engine: entity work.frame_engine
    port map(clk=>clk, rst=>rst, load_we=>we, start=>start, load_addr=>address,
      load_data=>rgb(7 downto 0), busy=>busy, done=>done, score_valid=>sv,
      byte_valid=>bv, score_out=>score, mask_byte=>octet, ticks_done=>ticks, rgb_writes=>open);

  process(clk)
  begin
    if rising_edge(clk) then
      if index_reg<384 then result_q <= result(index_reg); end if;
      if bv='1' and byte_count<384 then result(byte_count)<=octet; end if;
      if resetn='0' then
        prev<=x"0"; fault<='0'; pos<=0; pending<=0; selected<=0;
        cycles<=(others=>'0'); job<=(others=>'0');
        byte_count<=0; score_count<=0; held_score<=(others=>'0');
      else
        prev <= op;
        if pending>0 then
          pending<=pending-1;
          pos<=pos+1;
          rgb<=shift_right(rgb,8);
        end if;
        if op/=prev then
          case op is
            when x"F" =>
              if busy='0' then
                pos<=0; pending<=0; fault<='0';
              end if;
            when x"1" | x"2" =>
              if pending/=0 or busy='1' or pos>9213 then
                fault<='1';
              else
                rgb<=unsigned(control(23 downto 0));
                pending<=3;
              end if;
            when x"3" =>
              if start='0' then fault<='1'; end if;
            when others => null;
          end case;
        end if;
        if start='1' then
          job<=job+1;
          selected<=to_integer(unsigned(control(11 downto 0)));
          cycles<=(others=>'0');
          score_count<=0; byte_count<=0;
        elsif busy='1' then
          cycles<=cycles+1;
          if sv='1' then
            if score_count=selected then held_score<=score; end if;
            if score_count<3072 then score_count<=score_count+1; end if;
          end if;
          if bv='1' and byte_count<384 then byte_count<=byte_count+1; end if;
        end if;
      end if;
    end if;
  end process;

  with op select readback <=
    x"000000" & result_q when x"4",
    std_logic_vector(cycles) when x"5",
    std_logic_vector(held_score(31 downto 0)) when x"6",
    x"0000" & std_logic_vector(to_unsigned(ticks,8)) &
      std_logic_vector(held_score(39 downto 32)) when x"7",
    std_logic_vector(to_unsigned(byte_count,16)) & std_logic_vector(to_unsigned(pos,16)) when x"8",
    x"5346" & std_logic_vector(job) & "00000" & fault & busy & done when others;
end architecture;
