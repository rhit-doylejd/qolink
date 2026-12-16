with Interfaces;

package NEORV32.UART0 is

   subtype Baud_Rate is Positive range 2_400 .. 1_000_000;

   procedure Initialize (Baud : Baud_Rate := 115_200);

   procedure Put (C: Character);
   procedure Put (S: String);
   procedure Put_Line (S: String);

   procedure Put_Hex (Value : Interfaces.Unsigned_32);

   --  True if a received character is waiting.
   function Char_Available return Boolean;

   --  Wait for one received character.
   procedure Get (C : out Character);

   --  Read a line typed on the terminal, echoing it. Ends at CR or LF (the
   --  LF of a CR LF pair is skipped). Backspace/Delete erase. Printable
   --  characters beyond Item'Length are ignored; others are dropped.
   --  Item (Item'First .. Last) holds the line; Last = Item'First - 1 if empty.
   procedure Get_Line (Item : out String; Last : out Natural);

   end NEORV32.UART0;