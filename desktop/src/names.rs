//! One spelling for names services write differently («Оксимирон» and
//! «Oxxxymiron»). Only for comparing, never for showing. Same rules as the
//! phone's lib/names.dart.

fn as_latin(c: char) -> Option<char> {
    Some(match c {
        'а' => 'a', 'в' => 'b', 'е' | 'ё' => 'e', 'к' => 'k', 'м' => 'm', 'н' => 'h', 'о' => 'o',
        'р' => 'p', 'с' => 'c', 'т' => 't', 'у' => 'y', 'х' => 'x', 'і' => 'i',
        _ => return None,
    })
}

fn as_cyrillic(c: char) -> Option<char> {
    Some(match c {
        'a' => 'а', 'b' => 'в', 'c' => 'с', 'e' => 'е', 'h' => 'н', 'i' => 'і', 'k' => 'к',
        'm' => 'м', 'o' => 'о', 'p' => 'р', 't' => 'т', 'x' => 'х', 'y' => 'у',
        _ => return None,
    })
}

fn translit(c: char) -> Option<&'static str> {
    Some(match c {
        'а' => "a", 'б' => "b", 'в' => "v", 'г' => "g", 'д' => "d", 'е' | 'ё' => "e", 'ж' => "zh",
        'з' => "z", 'и' | 'й' => "i", 'к' => "k", 'л' => "l", 'м' => "m", 'н' => "n", 'о' => "o",
        'п' => "p", 'р' => "r", 'с' => "s", 'т' => "t", 'у' => "u", 'ф' => "f", 'х' => "h",
        'ц' => "ts", 'ч' => "ch", 'ш' | 'щ' => "sh", 'ъ' | 'ь' => "", 'ы' => "i", 'э' => "e",
        'ю' => "iu", 'я' => "ia", 'і' | 'ї' => "i", 'є' => "e",
        _ => return None,
    })
}

fn cyr(c: char) -> bool {
    ('\u{0400}'..='\u{04ff}').contains(&c)
}

fn one_script(word: &str) -> String {
    let has_c = word.chars().any(cyr);
    let has_l = word.chars().any(|c| c.is_ascii_lowercase());
    if !has_c || !has_l {
        return word.to_string();
    }
    let all_look_alike = word.chars().filter(|&c| cyr(c)).all(|c| as_latin(c).is_some());
    word.chars()
        .map(|c| if all_look_alike { as_latin(c).unwrap_or(c) } else { as_cyrillic(c).unwrap_or(c) })
        .collect()
}

fn squeeze(s: &str) -> String {
    let mut out = String::new();
    let mut last = None;
    for c in s.chars() {
        if Some(c) != last {
            out.push(c);
        }
        last = Some(c);
    }
    out
}

fn sound(word: &str) -> String {
    let w = word.replace("дж", "j");
    let mut t = String::new();
    for c in w.chars() {
        match translit(c) {
            Some(x) => t.push_str(x),
            None => t.push(c),
        }
    }
    let t = squeeze(&t)
        .replace("ph", "f")
        .replace("ck", "k")
        .replace("kh", "h")
        .replace("ch", "\u{1}")
        .replace('x', "ks")
        .replace('c', "k")
        .replace('\u{1}', "ch")
        .replace('q', "k")
        .replace('w', "v")
        .replace('y', "i");
    squeeze(&t)
}

pub fn spelling(s: &str) -> String {
    s.to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .map(|w| sound(&one_script(w)))
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn same_names() {
        assert_eq!(spelling("Оксимирон"), spelling("Oxxxymiron"));
        assert_eq!(spelling("Скриптонит"), spelling("Skriptonit"));
        assert_eq!(spelling("РНАRАОН"), spelling("PHARAOH"));
    }
}
