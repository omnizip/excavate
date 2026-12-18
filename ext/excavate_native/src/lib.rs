//! Magnus binding: the excavate extraction engine as a native Ruby
//! extension. Loading the extension defines `Excavate::Native`:
//! detect an archive's format, extract one level (`extract`), or
//! recursively expand nested archives (`extract_recursive`), each
//! returning an array of `[path, binary content]` pairs.

use excavate::walker::ExtractedFile;
use magnus::{function, prelude::*, Error, RArray, RString, Ruby};

fn error(err: impl std::fmt::Display) -> Error {
    let ruby = Ruby::get().expect("Ruby VM available in extension calls");
    Error::new(ruby.exception_runtime_error(), err.to_string())
}

fn pairs(ruby: &Ruby, out: Vec<ExtractedFile>) -> Result<RArray, Error> {
    let array = ruby.ary_new();
    for ExtractedFile { path, content } in out {
        let pair = ruby.ary_new();
        pair.push(path)?;
        pair.push(ruby.str_from_slice(&content))?;
        array.push(pair)?;
    }
    Ok(array)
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
    pairs(&ruby, out)
}

/// Recursively extract `data` (whose file name is `source_name`),
/// expanding nested archives in place under their own paths.
fn extract_recursive(data: RString, source_name: String) -> Result<RArray, Error> {
    let data = data.to_bytes();
    let ruby = Ruby::get().expect("Ruby VM available in extension calls");
    let out = excavate::walker::extract_recursive(&data, &source_name).map_err(error)?;
    pairs(&ruby, out)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // Idempotent: when the Ruby excavate gem has already defined the
    // module, the native surface lands under it as Excavate::Native.
    let parent = ruby.define_module("Excavate")?;
    let module = parent.define_module("Native")?;
    module.define_module_function("detect", function!(detect, 1))?;
    module.define_module_function("extract", function!(extract, 2))?;
    module.define_module_function("extract_recursive", function!(extract_recursive, 2))?;
    Ok(())
}
