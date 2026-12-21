package head_parameters is
  type head_array is array(0 to 5) of integer range -32768 to 32767;
  constant head : head_array := (120, 89, 44, -101, -100, -47);
end package;
