with Interfaces; use Interfaces;

package Schild_Multiboot_Check with
  SPARK_Mode => On
is
   pragma Elaborate_Body;

   type Validation_Result_Type is record
      Offset_Valid : Boolean := False;
      Magic_Ok     : Boolean := False;
      Checksum_Ok  : Boolean := False;
   end record;

   --  Validate a multiboot header (FIXME-free scaffold): the header must lie in
   --  the first 8 KiB, carry the magic 0x1BADB002, and satisfy the checksum
   --  rule magic + flags + checksum = 0 (mod 2^32).
   procedure Audit_Binary_Layout
     (Magic       : in Unsigned_32;
      Flags       : in Unsigned_32;
      Checksum    : in Unsigned_32;
      File_Offset : in Natural;
      Result      : out Validation_Result_Type)
   with
     Post => Result.Offset_Valid = (File_Offset <= 8192)
             and Result.Magic_Ok = (File_Offset <= 8192
                                      and Magic = 16#1BADB002#)
             and Result.Checksum_Ok = (File_Offset <= 8192
                                         and Magic = 16#1BADB002#
                                         and Magic + Flags + Checksum = 0);

end Schild_Multiboot_Check;
