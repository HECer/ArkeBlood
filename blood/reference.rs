#[path = "../crates/core/src/wildcard.rs"]
mod wildcard;

use std::io::{self, Read, Write};

fn main() -> io::Result<()> {
    let mut input = String::new();
    io::stdin().read_to_string(&mut input)?;
    let mut lines = input.lines();
    let Some(query) = lines.next() else {
        return Ok(());
    };
    let pattern = wildcard::Wildcard::new(query);
    let mut output = String::new();
    for name in lines {
        if pattern.is_match(name) {
            output.push_str(name);
            output.push('\n');
        }
    }
    io::stdout().write_all(output.as_bytes())
}
