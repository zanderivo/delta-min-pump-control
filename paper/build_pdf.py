"""Compile the IEEE LaTeX paper using Tectonic (or pdflatex + bibtex) and report layout diagnostics.

Usage:  python build_pdf.py [target.tex] [--sheet] [--pages]
Defaults to paper.tex if no .tex argument is given.
"""
import glob
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def find_latex_compiler():
    exe = shutil.which("tectonic")
    if exe:
        return ("tectonic", exe)
    hits = glob.glob(os.path.join(HERE, "..", "..", ".tools", "**", "tectonic.exe"), recursive=True)
    if hits:
        return ("tectonic", hits[0])
    pdf_exe = shutil.which("pdflatex")
    if pdf_exe:
        return ("pdflatex", pdf_exe)
    sys.exit("Neither tectonic nor pdflatex was found on PATH")


def compile_paper(tex_path, stem):
    kind, exe = find_latex_compiler()
    if kind == "tectonic":
        r = subprocess.run([exe, tex_path], cwd=HERE, capture_output=True, text=True, encoding="utf-8", errors="replace")
        return r.returncode, r.stdout + r.stderr

    bibtex = shutil.which("bibtex")
    out_log = []
    cmds = [[exe, "-interaction=nonstopmode", "-halt-on-error", tex_path]]
    if bibtex:
        cmds.append([bibtex, stem])
    cmds.extend([
        [exe, "-interaction=nonstopmode", "-halt-on-error", tex_path],
        [exe, "-interaction=nonstopmode", "-halt-on-error", tex_path],
    ])
    rc = 0
    for cmd in cmds:
        r = subprocess.run(cmd, cwd=HERE, capture_output=True, text=True, encoding="utf-8", errors="replace")
        out_log.append(r.stdout + r.stderr)
        if r.returncode != 0:
            rc = r.returncode
            break
    for ext in (".aux", ".bbl", ".blg", ".log", ".out", ".fls", ".fdb_latexmk", ".synctex.gz"):
        p = os.path.join(HERE, stem + ext)
        if os.path.isfile(p):
            os.remove(p)
    return rc, "\n".join(out_log)


def main():
    tex_arg = "paper.tex"
    for arg in sys.argv[1:]:
        if arg.endswith(".tex"):
            tex_arg = arg
            break
    tex_path = os.path.join(HERE, tex_arg)
    stem = os.path.splitext(os.path.basename(tex_path))[0]
    pdf_path = os.path.join(HERE, stem + ".pdf")
    prev_dir = os.path.join(HERE, f"_preview_{stem}")

    rc, out = compile_paper(tex_path, stem)
    for line in out.splitlines():
        if re.search(r"^error|Overfull|undefined|Double|Missing|Underfull", line):
            print(line)
    if rc != 0:
        print(out[-3000:])
        sys.exit(rc)
    import pymupdf
    doc = pymupdf.open(pdf_path)
    print(f"{stem}.pdf pages:", doc.page_count)
    if "--sheet" in sys.argv:
        from PIL import Image
        ims = []
        for pg in doc:
            pix = pg.get_pixmap(dpi=60)
            ims.append(Image.frombytes("RGB", (pix.width, pix.height), pix.samples))
        w, h = ims[0].size
        cols = 4
        rows = (len(ims) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * w, rows * h), "white")
        for i, im in enumerate(ims):
            sheet.paste(im, ((i % cols) * w, (i // cols) * h))
        os.makedirs(prev_dir, exist_ok=True)
        name = os.path.join(prev_dir, "sheet_%d.png" % int(time.time()))
        sheet.save(name)
        print("sheet:", name)
    if "--pages" in sys.argv:
        os.makedirs(prev_dir, exist_ok=True)
        for old in glob.glob(os.path.join(prev_dir, "page_*.png")):
            os.remove(old)
        for idx, pg in enumerate(doc, 1):
            pix = pg.get_pixmap(dpi=150)
            out_png = os.path.join(prev_dir, f"page_{idx:02d}.png")
            pix.save(out_png)
        print(f"rendered {doc.page_count} page PNGs in {prev_dir}")
    doc.close()


if __name__ == "__main__":
    main()
