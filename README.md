# Panóptico

Libera memoria RAM e hiberna servicios de Windows desde PowerShell.

Lo que cambia servicios o borra archivos se simula primero. Se aplica con `-Ejecutar`. Los servicios se pueden restaurar.

## Requisitos

- Windows 10 u 11.
- Windows PowerShell 5.1 o PowerShell 7.
- Consola de administrador para `ram2`, `ram3` y para aplicar cambios en servicios.

## Instalación

```powershell
git clone https://github.com/CarlosCarriel/Panoptico.git
cd Panoptico
. .\Panoptico.ps1
pan
```

## Antes de usar

- `ram1` cierra procesos de fondo sin preguntar. La lista está en `config.json`, `Ram1_Targets`.
- `ram3` cierra aplicaciones abiertas. Muestra la lista y pide confirmación. Se pierde lo que no se haya guardado.
- `hiber1`, `hiber2` y `hiber3` detienen servicios. Algunas funciones de Windows dejan de estar disponibles hasta usar `reversahiber`.
- `purga` y `purgap` borran archivos. Eso no se puede revertir.

## Comandos

| Comando | Qué hace | Administrador |
|---|---|---|
| `pan` | Muestra los comandos | No |
| `top` | Muestra memoria, procesos y GPU | No |
| `ram1` | Cierra procesos de fondo | No |
| `ram2` | Recorta la memoria de los procesos. No cierra ninguno | Sí |
| `ram3` | Cierra aplicaciones y recorta el resto | Sí |
| `hiber1` | Hiberna servicios de telemetría | Al aplicar |
| `hiber2` | Hiberna servicios de fabricantes (Lenovo, Adobe y otros) | Al aplicar |
| `hiber3` | Hiberna servicios de impresora, escáner, teclado táctil y biometría | Al aplicar |
| `reversahiber` | Devuelve los servicios a su estado original | Al aplicar |
| `panestado` | Muestra el estado de los servicios | No |
| `focalizar` | Edita la lista de aplicaciones protegidas | No |
| `purga` | Borra temporales, registros de Ollama y reportes de Windows | No |
| `purgap` | Cierra kernels de Jupyter y limpia pip y conda | No |
| `lab` | Abre Jupyter Lab y anota la sesión | No |
| `e` | Abre el Explorador en la carpeta actual | No |
| `ex` | Cierra la consola | No |

`hiber1`, `hiber2`, `hiber3`, `reversahiber`, `purga` y `purgap` simulan. Para aplicar, se agrega `-Ejecutar`.

## Uso

Al empezar a trabajar:

```powershell
top
ram1
hiber1
hiber1 -Ejecutar
top
```

Para volver atrás:

```powershell
reversahiber
reversahiber -Ejecutar
```

`reversahiber -Fabrica` incluye los servicios que apagó una versión anterior a la 3.1.

## Configuración

Todo está en `config.json`:

- `Ram1_Targets`: procesos que cierra `ram1`.
- `Ram3_Aggressive`: aplicaciones que cierra `ram3`.
- `VipProcesses`: aplicaciones que no se cierran ni se recortan. También se editan con `focalizar`.
- `Hibernation`: servicios de cada nivel.

El estado original de los servicios se guarda en `panoptico_estado.json`. Los cambios quedan en `panoptico_cambios.csv`.

## Sobre la memoria

La memoria recortada no es memoria ganada. Windows la mueve y las aplicaciones la vuelven a cargar cuando la usan. Sirve antes de una carga pesada, no como rutina.

El resultado depende del equipo y de lo que esté abierto. Para medirlo, usar `top` antes y después. Las cifras del Administrador de tareas pueden ser distintas: conviene comparar siempre con la misma herramienta.

## Pruebas

Versión 3.1.1: 25 de 25 en Windows PowerShell 5.1.26100 y en PowerShell 7.6.11, el 2026-12-26. Se hicieron con procesos y servicios simulados.

## Cambios

### 3.1.1

- `ram2` ya no cierra procesos.
- `ram1` ya no cierra `mysqld`: una base de datos cerrada a la fuerza puede perder datos.
- `ram3` muestra todo lo que va a cerrar y pide confirmación antes.
- `ram1`, `ram2` y `ram3` ya no fallan cuando la memoria cambia en más de 2 GB.
- `purga` no borra archivos recién extraídos ni sale de las carpetas temporales por un enlace.
- `purga` y `purgap` informan lo que se borró o cerró de verdad.
- `focalizar` permite quitar una aplicación por su número.

### 3.1

- El estado de los servicios se guarda en disco: `reversahiber` funciona después de reiniciar.
- `reversahiber` restaura el modo de inicio original. Con `-Fabrica` usa los valores de fábrica.
- `hiber`, `reversahiber`, `purga` y `purgap` simulan primero y aplican con `-Ejecutar`.
- Comando nuevo: `panestado`.
- Registro de cambios en `panoptico_cambios.csv`.

### 3.0

- El código se separa en `Panoptico.ps1`, `Panoptico_Core.psm1` y `config.json`.
- Vuelve el comando `lab`.
- Se retiran `ollama`, `red` y `verseguridad`.

## Contacto

Errores y sugerencias: abrir un Issue. No incluir datos personales en los registros.

## Licencia

MIT.

Versión 3.1.1. 2026-12-27.
Carlos Carriel Álvarez
