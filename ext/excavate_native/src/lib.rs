//! Magnus binding: the excavate single-level extraction as a native
//! Ruby extension. Loading the extension defines `Excavate::Native`:
//! detect an archive's format, or extract one level deep into
//! an array of `[path, binary content]` pairs (nested archive entries
//! stay raw leaf files, matching the Ruby excavate `extract` flow).

use excavate::walker::ExtractedFile;
use magnus::{function, prelude::*, Error, RArray, RString, Ruby};

fn error(err: impl std::fmt::Display) -> Error {
    let ruby = Ruby::get().expect("Ruby VM available in extension calls");
    Error::new(ruby.exception_runtime_error(), err.to_string())
}

/// The archive format of `data` (e.g. `"zip"`), or `nil`.
fn detect(data: RString) -> Option<&'static str> {
    let data = data.to_bytes();
    excavate::detect_bytes(&data)
}

/// Extract `data` (whose file name is `source_name`) once, returning
/// `[path, content]` pairs.
fn extract(data: RString, source_name: String) -> Result<RArray, Error> {
    let data = data.to_bytes();
    let ruby = Ruby::get().expect("Ruby VM available in extension calls");
    let mut out = Vec::new();
    excavate::walker::extract_once(&data, &source_name, 0, &mut out).map_err(error)?;
    let array = ruby.ary_new();
    for ExtractedFile { path, content } in out {
        let pair = ruby.ary_new();
        pair.push(path)?;
        pair.push(ruby.str_from_slice(&content))?;
        array.push(pair)?;
    }
    Ok(array)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // Idempotent: when the Ruby excavate gem has already defined the
    // module, the native surface lands under it as Excavate::Native.
    let parent = ruby.define_module("Excavate")?;
    let module = parent.define_module("Native")?;
    module.define_module_function("detect", function!(detect, 1))?;
    module.define_module_function("extract", function!(extract, 2))?;
    Ok(())
}
