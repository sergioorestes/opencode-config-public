Você vai escrever ou revisar Python para um alvo ACIMA do 3.12, ou responder se algo existe acima dele. A folha abaixo é a forma CERTA, afirmada, com a versão colada em cada símbolo, e cada exemplo dela foi EXECUTADO em 3.13.12 e 3.14.3 nesta máquina.

!`cat ~/.config/opencode/docs/python313-314.md`

Duas regras ao usar isto. (1) O ALVO PADRÃO DESTA MÁQUINA CONTINUA SENDO 3.12: nada aqui vai para código de projeto que roda 3.12 — para escrever no alvo, o documento é o do `/python312`. (2) "Não existe" é afirmação sobre TODAS as versões; a frase segura é "não existe no alvo 3.12". O que não estiver na folha, confirme com `uv run --python 3.14 --no-project python -c ...` antes de afirmar em qualquer direção. Agora, sobre o que eu preciso: $ARGUMENTS
