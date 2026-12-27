LATEX = pdflatex -interaction=nonstopmode -halt-on-error
.DELETE_ON_ERROR:
all: slides.pdf notes.pdf
slides.pdf: slides.tex
	for i in 1 2; do $(LATEX) slides.tex >/dev/null || { tail -30 slides.log; exit 1; }; done
notes.pdf: slides.tex
	for i in 1 2; do $(LATEX) -jobname=notes '\def\withnotes{1}\input{slides.tex}' >/dev/null || { tail -30 notes.log; exit 1; }; done
clean:
	rm -f *.aux *.log *.nav *.out *.snm *.toc
