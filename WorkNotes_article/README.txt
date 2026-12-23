WorkNotes. Курсовой проект
Джиоев Егор Андреевич, ДЭ 21-25
Руководитель — Калитвин Владимир Анатольевич

Готовый документ — WorkNotes.pdf.
Для редактирования откройте main.tex. Разделы находятся в соседних файлах .tex.
Оставьте каталоги fonts и figures рядом с исходниками.

Для сборки откройте PowerShell в распакованной папке WorkNotes и выполните
две команды для обновления оглавления и ссылок.

xelatex -interaction=nonstopmode -halt-on-error main.tex
xelatex -interaction=nonstopmode -halt-on-error main.tex

Результат сборки — main.pdf. В Overleaf выберите компилятор XeLaTeX.
