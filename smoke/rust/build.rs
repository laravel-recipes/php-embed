// Passes php-embed's linker flags (PHP_EMBED_LDFLAGS, from php-embed.env) to rustc.
fn main() {
    let root = std::env::var("PHP_EMBED_ROOT").expect("set PHP_EMBED_ROOT to the unpacked archive");
    let flags = std::env::var("PHP_EMBED_LDFLAGS").expect("source php-embed.env first");
    for flag in flags.replace("$PHP_EMBED_ROOT", &root).split_whitespace() {
        if let Some(dir) = flag.strip_prefix("-L") {
            println!("cargo:rustc-link-search=native={dir}");
        } else if let Some(lib) = flag.strip_prefix("-l") {
            println!("cargo:rustc-link-lib={lib}");
        } else {
            println!("cargo:rustc-link-arg={flag}");
        }
    }
    println!("cargo:rerun-if-env-changed=PHP_EMBED_LDFLAGS");
}
