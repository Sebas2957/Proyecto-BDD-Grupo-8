## API y roles (Hito 5)

### Cómo se levanta

Desde la carpeta del entorno (la que tiene `docker-compose.yml`):

```bash
# 1. Base vacía: corren solos postgres/init/01 a 05 (esquema, programación, datos, reportes, roles)
docker compose down && docker compose run --rm postgres sh -c "rm -rf /var/lib/postgresql/data/*"
docker compose up -d postgres

# 2. La API: copiar el CONTENIDO de api/ en node/proyecto/ (package.json queda en node/proyecto/package.json;
#    se reemplaza el server.js anterior, que se conectaba como superusuario)
docker compose up -d node
docker compose logs -f node      # debe terminar en "API en http://localhost:3000"
```

Documentación interactiva: `http://localhost:3000/docs`. Pruebas: `api/pruebas.http` (extensión REST Client de VS Code).

### Roles de la base

Cinco roles sin superusuario, creados en `postgres/init/05_roles.sql` (misma copia en `postgres/scripts/roles.sql`). La matriz está en `docs/matriz-permisos.md`. La API se conecta con uno distinto por perfil y nunca como `curso`.

| Rol | Contraseña **de desarrollo** |
|---|---|
| `g8_lector` | `lector2026` |
| `g8_bibliotecario` | `bibliotecario2026` |
| `g8_administrador` | `admin2026` |
| `g8_auditor` | `auditor2026` |
| `g8_autenticador` | `login2026` |

La API las lee de las variables `DB_USUARIO_<PERFIL>` y `DB_CLAVE_<PERFIL>` (por ejemplo `DB_CLAVE_LECTOR`) y, si no existen, usa estas. En un servidor real serían otras y no estarían en el repositorio.

Batería de permisos: `docker compose exec postgres psql -U curso -d curso -f /scripts/pruebas-permisos.sql` (todas las filas deben dar ✔).

### Cuentas de prueba de la API (contraseña `biblioteca2026`)

| Perfil | Correo |
|---|---|
| lector | `lector@correo-ejemplo.edu.co` |
| bibliotecario | `bibliotecario@correo-ejemplo.edu.co` |
| administrador | `admin@correo-ejemplo.edu.co` |
| auditor | `auditor@correo-ejemplo.edu.co` |

### Endpoints

| Método | Ruta | Perfil | Qué hace en la base |
|---|---|---|---|
| POST | `/login` | público | `cuenta_para_login(correo)` y `bcrypt.compare` en la API |
| POST | `/logout` | cualquiera | borra la sesión |
| GET | `/libros?q=` | lector, bibliotecario | `SELECT` en la vista `catalogo` |
| GET | `/libros/:id` | lector, bibliotecario | `SELECT` en `catalogo` |
| POST | `/libros` | bibliotecario | `INSERT` en `libro` |
| PUT | `/libros/:id` | bibliotecario | `UPDATE` de `libro` |
| DELETE | `/libros/:id` | bibliotecario | baja: `libro.activo = false` |
| POST | `/libros/:id/ejemplares` | bibliotecario | `INSERT` en `ejemplar` |
| PUT | `/libros/:id/portada` | bibliotecario | `UPDATE libro.portada_url` |
| POST | `/portadas/sincronizar` | bibliotecario | busca portadas en Google Books / Open Library y las guarda en `libro` |
| GET | `/ejemplares/disponibles` | bibliotecario | ejemplares sin préstamo abierto |
| GET | `/resumen` | bibliotecario | cifras del panel de inicio |
| GET | `/lectores` | bibliotecario | vista `lectores` + `usuario_en_mora` |
| POST | `/lectores` | bibliotecario | `INSERT` en la vista `lectores` (hash bcrypt) |
| PUT | `/lectores/:id` | bibliotecario | `UPDATE` de la vista `lectores` |
| DELETE | `/lectores/:id` | bibliotecario | baja: `activo = false` (trigger `usuario_baja_validar`) |
| GET | `/lectores/:id/prestamos` | bibliotecario | `prestamos_de(id)` |
| GET | `/prestamos?abiertos=true` | bibliotecario | `SELECT` en `prestamos` unido a `lectores`, `ejemplar` y `libro` (con nombres y mora) |
| POST | `/prestamos` | bibliotecario | `CALL registrar_prestamo` |
| POST | `/prestamos/:id/devolucion` | bibliotecario | `CALL registrar_devolucion` |
| GET | `/mis-prestamos` | lector | `prestamos_de(id de la sesión)` |
| GET | `/reportes/:nombre` | auditor | `SELECT` en una de las 4 vistas (lista blanca) |
| GET | `/cuentas` | administrador | `SELECT` en `usuario` sin `contrasena` |
| POST | `/cuentas` | administrador | `INSERT` en la vista `bibliotecarios` (hash bcrypt) |
| PATCH | `/cuentas/:id` | administrador | `UPDATE activo` en `bibliotecarios` |

### Respaldo y restauración

```bash
# Respaldo del esquema en formato propio (queda en la carpeta actual; *.dump está en .gitignore)
docker compose exec -T postgres pg_dump -U curso -d curso -n biblioteca -Fc > biblioteca.dump

# Comprobarlo en otra base, sin tocar la original
docker compose exec -T postgres psql -U curso -d curso -c "CREATE DATABASE copia;"
docker compose exec -T postgres pg_restore -U curso -d copia < biblioteca.dump
docker compose exec -T postgres psql -U curso -d copia -c "SELECT (SELECT count(*) FROM biblioteca.libro) AS libros, (SELECT count(*) FROM biblioteca.usuario) AS usuarios, (SELECT count(*) FROM biblioteca.prestamos) AS prestamos;"
docker compose exec -T postgres psql -U curso -d curso -c "DROP DATABASE copia;"
```

Los permisos viajan en el respaldo, pero los roles `g8_*` no: en otro servidor hay que crearlos antes (`roles.sql` o `pg_dumpall --roles-only`).
