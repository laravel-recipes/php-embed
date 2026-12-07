//! Links php-embed into a Rust program through PHP's embed SAPI, with no
//! bindings crate, and runs check.php. A Rust server would start the same way.
use std::ffi::{c_char, c_int, CString};

/// PHP's zval, enough of it to read an integer result.
#[repr(C)]
struct Zval {
    lval: i64,
    type_info: u32,
    u2: u32,
}
const IS_LONG: u32 = 4;

extern "C" {
    fn php_embed_init(argc: c_int, argv: *mut *mut c_char) -> c_int;
    fn php_embed_shutdown();
    fn zend_eval_string(code: *const c_char, retval: *mut Zval, name: *const c_char) -> c_int;
}

fn main() {
    let script = std::env::args().nth(1).expect("usage: smoke <check.php>");
    // An expression, so its value comes back in `retval`: 1 when check.php passed.
    let code = CString::new(format!(
        "(function () {{ ob_start(); require {script:?}; $out = ob_get_clean(); \
         echo 'rust embed: ', $out; return str_starts_with($out, 'ok') ? 1 : 0; }})()"
    ))
    .unwrap();
    let name = CString::new("smoke").unwrap();
    let mut argv = [CString::new("smoke").unwrap().into_raw()];
    let mut retval = Zval { lval: 0, type_info: 0, u2: 0 };
    unsafe {
        if php_embed_init(1, argv.as_mut_ptr()) != 0 {
            eprintln!("php_embed_init failed");
            std::process::exit(1);
        }
        let status = zend_eval_string(code.as_ptr(), &mut retval, name.as_ptr());
        php_embed_shutdown();
        let passed = status == 0 && (retval.type_info & 0xff) == IS_LONG && retval.lval == 1;
        std::process::exit(if passed { 0 } else { 1 });
    }
}
