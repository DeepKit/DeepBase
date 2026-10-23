program W64Probe;
{$APPTYPE CONSOLE}
begin
  WriteLn('W64 OK ', SizeOf(Pointer) * 8, '-bit');
end.
