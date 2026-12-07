# ADR 0013 — Three tabs: 내 회사, 공시, 찾기

Accepted, 2026-12-07 (D137).

The app had 기업 / 소식 / 용어 tabs. A reader's first question is how the companies they follow
are doing, then what those companies filed, then finding something else. The tabs now follow
that order: 내 회사 (followed companies as cards), 공시 (every filing, newest first), 찾기
(directory, search, glossary, About). iPad and Mac show the same three as sidebar items.

Back always returns to the screen the reader came from, including across tabs.

Consequences: the glossary is no longer a top-level tab; the followed-companies sheet and the
market picker go away; UI tests that name the old tabs are rewritten.
