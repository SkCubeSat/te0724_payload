library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- One event updating one neuron. The caller owns state RAM and FIFO timing.
entity if_update is
  port (potential, weight, threshold : in signed(15 downto 0);
        next_potential : out signed(15 downto 0);
        spike : out std_logic);
end entity;

architecture rtl of if_update is
begin
  process(potential, weight, threshold)
    variable total : signed(16 downto 0);
  begin
    total := resize(potential, 17) + resize(weight, 17);
    spike <= '0';
    if total > resize(threshold, 17) then
      spike <= '1';
      next_potential <= (others => '0');
    elsif total < -32768 then
      next_potential <= to_signed(-32768, 16);
    else
      next_potential <= resize(total, 16);
    end if;
  end process;
end architecture;
