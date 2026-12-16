# Entorno Docker del curso — PostgreSQL + pgAdmin + Node.js

Un único `docker-compose.yml` para **todas las prácticas del semestre y el
proyecto final**. No se clona ni se copia por práctica: se levanta una vez y
se reutiliza, cambiando solo el contenido de tres carpetas. Pensado para que
enseñar/aprender sea fácil, no para producción (credenciales de ejemplo,
todo en `localhost`, sin TLS).

## Qué trae

| Servicio | Imagen | Para qué | Puerto en tu máquina |
|---|---|---|---|
| `postgres` | `postgres:16` | El motor relacional del curso | `localhost:5432` |
| `pgadmin` | `dpage/pgadmin4` | Administración gráfica de Postgres | `localhost:5050` |
| `node` | `node:20-alpine` | Corre el proyecto Node.js de la práctica/proyecto | `localhost:3000` |

## Estructura (lo único que necesitas tocar)

```
entorno-docker/
├── docker-compose.yml
├── .env.example              # copiar a .env si quieres cambiar credenciales/puertos
├── postgres/
│   ├── init/                 # scripts que corren UNA vez (base vacía) — esquema + datos semilla
│   ├── scripts/               # scripts sueltos para correr a mano cuando quieras
│   └── data/                  # ahí vive la base de datos en tu disco (no tocar a mano)
├── pgadmin/
│   └── servers.json           # conexión a "postgres" precargada en pgAdmin
│                               # (la config/sesión de pgAdmin vive en un volumen
│                               #  Docker nombrado, no en una carpeta visible)
└── node/
    ├── docker-entrypoint.sh
    └── proyecto/               # AQUÍ va el código de tu práctica o proyecto final
```

Cada subcarpeta tiene su propio `README.md` con el detalle.

## Requisitos

- Docker Desktop (Windows/Mac) o Docker Engine + Docker Compose Plugin (Linux).
- Verifica con: `docker compose version`.

## Primer arranque

```bash
cd entorno-docker
docker compose up -d
```

Eso levanta los tres servicios. La primera vez, Postgres ejecuta los
scripts de `postgres/init/` (si hay alguno) para crear el esquema inicial.

- **PostgreSQL:** `localhost:5432`, usuario/clave `curso`, base `curso`.
- **pgAdmin:** abre `http://localhost:5050` — el servidor "Curso -
  PostgreSQL" ya está precargado, solo pide la contraseña de Postgres
  (`curso`) la primera vez y luego la recuerda.
- **Node:** si `node/proyecto/` tiene un `package.json`, tu app queda
  disponible en `http://localhost:3000` (o el puerto que uses).

Solo necesitas Postgres y pgAdmin encendidos (por ejemplo, en las semanas de
SQL puro, sin API)? Levanta solo esos dos:

```bash
docker compose up -d postgres pgadmin
```

Importar datos semilla

Los scripts en postgres/init/ corren automáticamente cuando la base de
datos está vacía. Para volver a cargarlos desde cero:

```Bash
docker compose down --remove-orphans
docker compose run --rm postgres sh -c "rm -rf /var/lib/postgresql/data/*"
docker compose up -d
```

Fallas comunes y cómo resolverlas

Puerto 5432 ocupado (address already in use): tras reinicios o
apagones puede quedar un Postgres local o un contenedor usando el puerto
5432. Libéralo y vuelve a levantar:
    
```Bash
ss -tulpn | grep 5432
sudo systemctl stop postgresql 2>/dev/null || true
   docker compose down --remove-orphans
docker compose up -d
```
service "postgres" is not running o error de conexión: revisa que
curso_postgres esté en healthy y reinicia Node si hizo falta:

```Bash
docker compose ps
docker compose logs --tail=30 postgres
docker compose restart node
```

## Flujo de trabajo típico por práctica

**Prácticas de SQL/modelado (solo Postgres + pgAdmin):**

1. Reemplaza los archivos de `postgres/init/` por el `.sql` de la práctica
   (esquema + datos semilla).
2. Si ya habías usado el entorno antes, borra los datos para que el init
   vuelva a correr: `docker compose down && rm -rf postgres/data/*`.
3. `docker compose up -d postgres pgadmin` y trabaja desde pgAdmin, o por
   línea de comandos: `docker compose exec postgres psql -U curso -d curso`.

**Prácticas de API REST / proyecto final (Postgres + Node):**

1. Coloca el proyecto Node.js en `node/proyecto/` (ver su README).
2. `docker compose up -d`.
3. Edita el código con tu editor normal en tu máquina — el contenedor ve los
   cambios al instante; si usas `nodemon` en el script `dev`, la app se
   reinicia sola.

## Comandos que vas a usar seguido

```bash
docker compose up -d              # levantar todo en segundo plano
docker compose ps                 # ver qué está corriendo
docker compose logs -f node       # ver logs en vivo de un servicio (postgres | pgadmin | node)
docker compose exec node sh       # abrir una terminal dentro del contenedor de Node
docker compose exec postgres psql -U curso -d curso   # abrir psql
docker compose restart node       # reiniciar Node (p. ej. después de crear package.json)
docker compose down               # apagar todo (los datos NO se borran)
```

## Cómo empezar de cero (borrar todo y volver a construir)

```bash
docker compose down
rm -rf postgres/data/*
docker compose up -d
```

Eso reinicia Postgres desde cero. La configuración de pgAdmin (conexiones
guardadas) vive aparte, en un volumen de Docker — si también quieres
reiniciarla: `docker compose down -v` (esto sí borra ese volumen, además de
parar los contenedores; los datos de Postgres en `postgres/data/` no se
tocan porque son una carpeta del host, no un volumen).

En Linux, si `rm -rf postgres/data/*` da "Permission denied": Postgres deja
su carpeta de datos con permisos restringidos (dueño el usuario interno del
contenedor), es normal. Bórrala desde dentro de Docker en vez de a mano:

```bash
docker compose run --rm postgres sh -c "rm -rf /var/lib/postgresql/data/*"
```

## Preguntas frecuentes

**¿Pierdo mis datos si apago el computador?**
No. `postgres/data/` es una carpeta normal en tu disco (bind mount), no algo
interno de Docker — sobrevive a `docker compose down`, reinicios y
apagones. Solo se pierde si la borras a propósito (ver arriba). La
configuración de pgAdmin vive en un volumen de Docker aparte y también
persiste igual, salvo que corras `docker compose down -v`.

**¿Puedo usar el mismo entorno para el proyecto final?**
Sí, es justo la idea: mismas tres carpetas, mismo `docker-compose.yml`.
Cambia el contenido de `postgres/init/` y `node/proyecto/` por los del
proyecto y sigue igual.

**¿Cómo cambio el puerto porque ya tengo algo corriendo en 5432/5050/3000?**
Copia `.env.example` a `.env` y cambia `POSTGRES_PORT`, `PGADMIN_PORT` o
`NODE_PORT`. No hace falta tocar `docker-compose.yml`.

**¿Cómo conecto mi código Node a Postgres?**
Desde dentro del contenedor, el host de la base es `postgres` (nombre del
servicio), no `localhost`. Con la librería `pg`, `new Pool()` sin
argumentos ya funciona: toma host/usuario/clave/base de las variables de
entorno que el `docker-compose.yml` le pasa al contenedor `node`.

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
| GET | `/lectores` | bibliotecario | vista `lectores` + `usuario_en_mora` |
| POST | `/lectores` | bibliotecario | `INSERT` en la vista `lectores` (hash bcrypt) |
| PUT | `/lectores/:id` | bibliotecario | `UPDATE` de la vista `lectores` |
| DELETE | `/lectores/:id` | bibliotecario | baja: `activo = false` (trigger `usuario_baja_validar`) |
| GET | `/lectores/:id/prestamos` | bibliotecario | `prestamos_de(id)` |
| GET | `/prestamos?abiertos=true` | bibliotecario | `SELECT` en `prestamos` |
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


