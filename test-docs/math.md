# LaTeX math

Inline math follows the text: $E = mc^2$, $x_i^2$, and $\frac{a}{b}$.
It also works with **bold text** and *emphasis* alongside an equation.

$$
x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}
$$

Display math on one line: $$\sum_{k=1}^{n} k = \frac{n(n+1)}{2}$$

$$
\begin{pmatrix}
a & b \\
c & d
\end{pmatrix}
$$

- A list item with $\alpha + \beta = \gamma$.
- Another with $\sqrt{x^2 + y^2}$.

> A quote with $e^{i\pi} + 1 = 0$.

| Quantity | Formula |
| --- | --- |
| Area | $\pi r^2$ |
| Circumference | $2\pi r$ |

Literal dollars: \$5 and \$10. Ordinary prices: $5 and $10.
Inline code: `$x^2$` and `` `$y$` ``.

```latex
$$\text{This code stays literal}$$
$x^2$
```

Unmatched delimiter: $x + y. Invalid LaTeX stays readable: $\invalidcommand{x}$.
