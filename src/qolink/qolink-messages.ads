--  QOLink.Messages: messages longer than one 32-byte datagram.
--
--  The link carries fixed 32-byte datagrams (spec v1). This layer splits a
--  message of up to Max_Length bytes into fragments, one per datagram, and
--  puts them back together at the other end. Pure logic, no hardware
--  access; the caller sends and receives the frames with QOLink.Driver.
--
--  Fragment layout (one datagram, multi-byte values big-endian):
--
--    Byte   Field
--    0      magic 'M'
--    1      kind (bits 6..0: 1 Text, 2 Binary, 3 Numbers) + echo flag (bit 7)
--    2      message id
--    3      fragment index, 0 .. count - 1
--    4      fragment count, 1 .. Max_Fragments
--    5      data bytes in this fragment, 0 .. Data_Per_Fragment
--    6..31  data
--
--  Every fragment but the last is full. All fragments of a message go on
--  the same class, so they arrive in order (each class is a FIFO); a lost
--  fragment shows up as a gap and the partial message is dropped.

with Interfaces;   use Interfaces;
with QOLink.Types; use QOLink.Types;

package QOLink.Messages
  with SPARK_Mode
is

   Max_Length        : constant := 256;
   Data_Per_Fragment : constant := 26;
   Max_Fragments     : constant := 10;   --  ceiling (256 / 26)

   Header_Bytes : constant := 6;
   Magic        : constant Unsigned_8 := Character'Pos ('M');

   subtype Message_Length is Natural range 0 .. Max_Length;
   subtype Message_Index  is Positive range 1 .. Max_Length;
   type Message_Data is array (Message_Index) of Unsigned_8;

   type Message_Kind is (Text, Binary, Numbers);

   type Message is record
      Kind   : Message_Kind   := Text;
      Id     : Unsigned_8     := 0;
      Echo   : Boolean        := False;   --  True on the way back
      Length : Message_Length := 0;
      Data   : Message_Data   := [others => 0];
   end record;

   subtype Fragment_Count is Positive range 1 .. Max_Fragments;
   subtype Fragment_Index is Natural range 0 .. Max_Fragments - 1;
   subtype Fragment_Bytes is Natural range 0 .. Data_Per_Fragment;

   --  Number of fragments for a message of Length bytes (an empty message
   --  still takes one).
   function Fragments (Length : Message_Length) return Fragment_Count is
     (if Length = 0 then 1
      else (Length + Data_Per_Fragment - 1) / Data_Per_Fragment);

   --  Data bytes carried by fragment Index.
   function Bytes_In
     (Length : Message_Length; Index : Fragment_Index) return Fragment_Bytes
   is (if Length <= Index * Data_Per_Fragment then 0
       else Natural'Min (Data_Per_Fragment, Length - Index * Data_Per_Fragment))
   with Pre => Index < Fragments (Length);

   --  Fragment Index of M, ready for Driver.Send.
   function Make_Fragment
     (M : Message; Index : Fragment_Index) return Payload
   with
     Pre  => Index < Fragments (M.Length),
     Post =>
       Make_Fragment'Result (0) = Magic
       and then Make_Fragment'Result (2) = M.Id
       and then Make_Fragment'Result (3) = Unsigned_8 (Index)
       and then Make_Fragment'Result (4) = Unsigned_8 (Fragments (M.Length))
       and then Make_Fragment'Result (5) = Unsigned_8 (Bytes_In (M.Length, Index))
       and then
         (for all K in 0 .. Bytes_In (M.Length, Index) - 1 =>
            Make_Fragment'Result (Byte_Index (Header_Bytes + K))
              = M.Data (Index * Data_Per_Fragment + K + 1));

   --  True if Payload carries a fragment of a message (any kind).
   function Is_Fragment (P : Payload) return Boolean is
     (P (0) = Magic);

   --  Same kind, id and content (the Echo flag is not compared).
   function Same_Content (A, B : Message) return Boolean is
     (A.Kind = B.Kind
      and then A.Id = B.Id
      and then A.Length = B.Length
      and then (for all I in 1 .. A.Length => A.Data (I) = B.Data (I)));

   ---------------------------------------------------------------------------
   --  Reassembly: one Assembly per class
   ---------------------------------------------------------------------------
   type Assembly is private;

   Empty_Assembly : constant Assembly;

   type Assembly_Result is
     (Not_A_Message,   --  the frame is not a message fragment; ignored
      In_Progress,     --  fragment stored, more to come
      Complete,        --  Whole holds the finished message
      Dropped);        --  fragment missing or out of order: partial dropped

   --  Feed one received frame (all frames of one class go to one Assembly).
   --  Missed comes from the driver: a lost frame inside a message drops it.
   procedure Add_Fragment
     (A      : in out Assembly;
      Frame  : RX_Frame;
      Result : out Assembly_Result;
      Whole  : out Message)
   with
     Post =>
       (if Result = Complete
        then Whole.Length <= Max_Length
             and then Fragments (Whole.Length) = Unsigned_8'Pos (Frame.Data (4)));

private

   type Assembly is record
      Active : Boolean        := False;
      Kind   : Message_Kind   := Text;
      Id     : Unsigned_8     := 0;
      Echo   : Boolean        := False;
      Count  : Fragment_Count := 1;
      Next   : Natural range 0 .. Max_Fragments := 0;   --  next index expected
      Length : Message_Length := 0;
      Data   : Message_Data   := [others => 0];
   end record;

   Empty_Assembly : constant Assembly := (others => <>);

end QOLink.Messages;
