(** Случайные значения и их запись в шестнадцатеричную строку.

    Источник — [/dev/urandom] через [Unix]: отдельный RNG, чья инициализация
    легко забывается, молча даёт предсказуемые значения. Из этого модуля
    берутся и токены учёток, и одноразовые значения входа. *)

let random_bytes n =
  let ic = Unix.openfile "/dev/urandom" [ Unix.O_RDONLY ] 0 in
  let buf = Bytes.create n in
  Fun.protect
    ~finally:(fun () -> Unix.close ic)
    (fun () ->
      let rec fill offset =
        if offset = n then ()
        else
          let count = Unix.read ic buf offset (n - offset) in
          fill (offset + count)
      in
      fill 0);
  buf

let to_hex bytes =
  let hex = "0123456789abcdef" in
  let len = Bytes.length bytes in
  let out = Bytes.create (len * 2) in
  for i = 0 to len - 1 do
    let b = Char.code (Bytes.get bytes i) in
    Bytes.set out (i * 2) hex.[b lsr 4];
    Bytes.set out ((i * 2) + 1) hex.[b land 0xf]
  done;
  Bytes.to_string out

(** Случайная шестнадцатеричная строка: [n] — число байт на выход. *)
let random_hex n = to_hex (random_bytes n)
