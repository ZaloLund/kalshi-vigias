# kalshi-vigias

Vigías de **práctica** para los mercados de 15 minutos de NEAR y BTC en Kalshi.

- Solo leen datos públicos (la API de Kalshi, su índice y los precios de exchanges).
- **Nunca compran nada:** cada vez que salta una regla, anotan una compra de **plata de mentira** de 1 contrato.
- `tools/kalshi_practica.ps1` cruza esas compras con el resultado oficial y muestra, por regla, cuánto habría ganado o perdido (con la comisión de Kalshi), además de una banca de mentira de $50, versiones A/B y sugerencias desde 100 compras.
- Corren en GitHub Actions (`.github/workflows/vigias.yml`) y guardan los resultados en `registros/`.

No es un consejo de inversión ni un bot de trading real.
