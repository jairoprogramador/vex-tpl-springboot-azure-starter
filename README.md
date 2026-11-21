# vex-tpl-springboot-azure-starter

Plantilla de pipeline de vex que despliega una aplicación Spring Boot en **Azure Container Apps**, sin ningún secreto: el pipeline entra a Azure con identidad federada (OIDC).

| Paso | Qué hace | Entra a Azure |
|---|---|---|
| `test` | `mvn clean verify` | no |
| `supply` | Terraform: registro de contenedores, entorno de Container Apps y la app | sí |
| `package` | `az acr build`: la imagen se construye en Azure, y se anota su digest | sí |
| `deploy` | Despliega esa imagen **por digest** y espera a que `/actuator/health` responda `UP` | sí |

Ambientes: `sand`, `stag` y `prod`.

## Cómo se conecta la nube

Contrato requerido: `azure/v1`.

```
az login
vex bootstrap <ambiente>
vex run deploy <ambiente>
```

`vex bootstrap` aplica **el bootstrap de este pipeline** (`bootstrap/azure/`) con tu sesión de `az`. vex no decide qué permisos se dan: aplica lo que dice esa carpeta, te lo enseña antes y espera tu confirmación. Tu cuenta debe poder crear grupos de recursos y asignar roles en la suscripción (por ejemplo, Owner).

Lo único que añade vex es la confianza: después de desplegar la plantilla crea la credencial federada `vex-oidc` sobre la identidad de despliegue. La plantilla no trae credenciales federadas.

## Qué crea el bootstrap

Un despliegue de suscripción llamado `vex-bootstrap-<slug>-<ambiente>`, por cada ambiente:

| Recurso | Nombre | Para qué |
|---|---|---|
| Grupo de recursos de carga | `rg-vex-<slug>-<ambiente>` | Donde el pipeline crea la infraestructura de la app |
| Grupo de recursos de identidades | `rg-vex-<slug>-<ambiente>-id` | Separa las identidades y el estado de Terraform de lo que el pipeline puede gestionar |
| Identidad de despliegue | `id-vex-<slug>-<ambiente>-deploy` | Con la que el pipeline entra a Azure |
| Identidad `pull` | `id-vex-<slug>-<ambiente>-pull` | Con la que la app descarga su imagen |
| Candado `CanNotDelete` | `vex-protect-identities` | Evita borrar por accidente el grupo de identidades |
| Cuenta de almacenamiento | `st<único><nombre>` (24 caracteres) con el contenedor `tfstate`, en el grupo de identidades | Estado de Terraform. Sin llaves de cuenta, sin acceso público, con versiones |
| Presupuesto (opcional) | `vex-<slug>-<ambiente>` | Aviso al 80 % del gasto mensual del grupo de carga |

Los dos grupos llevan las etiquetas `vex:managed`, `vex:project` y `vex:environment`.

### Permisos que da, y a quién

| Identidad | Rol | Ámbito |
|---|---|---|
| Despliegue | Contributor | Grupo de recursos de carga |
| Despliegue | Storage Blob Data Contributor | Contenedor `tfstate` de la cuenta de estado |
| Despliegue | Managed Identity Operator | Identidad `pull` |
| `pull` | AcrPull | Grupo de recursos de carga |

No hay ningún rol sobre la suscripción, ni Owner, ni User Access Administrator: el pipeline no puede asignar roles ni tocar sus propias identidades.

Por qué cada uno:

- **Contributor sobre el grupo de carga**: `supply` crea en él el registro, el entorno y la app; `package` construye la imagen en el registro (`az acr build` exige permisos de gestión sobre el registro, no basta `AcrPush`).
- **Storage Blob Data Contributor sobre el contenedor**: Terraform lee, escribe y bloquea su estado. Es un rol de datos y va solo sobre el contenedor. La cuenta vive en el grupo de identidades, donde la identidad de despliegue no gestiona nada: si estuviera en el grupo de carga, su Contributor le dejaría reactivar las llaves de cuenta, quitar el versionado o borrarla.
- **Managed Identity Operator sobre `pull`**: para asignar esa identidad a la app, sin poder cambiarle credenciales ni permisos.
- **AcrPull sobre el grupo de carga**: la app descarga su imagen. Va sobre el grupo y no sobre el registro porque el registro lo crea después el paso `supply`.

Nada se comparte entre ambientes: cada uno tiene sus grupos, su registro, su estado y sus identidades, así que la identidad de `sand` no puede tocar nada de lo que usa `prod`.

### Despliegue por digest

`package` construye `app:<versión>` y anota el digest (`sha256:…`) de la imagen; `deploy` despliega `app@sha256:…`, nunca la etiqueta. Una etiqueta se puede mover a otra imagen; un digest identifica el contenido. No se publica `latest`.

### Presupuesto

Por defecto no se crea. Azure exige un importe y al menos un correo de aviso, y vex solo pasa a la plantilla `projectId`, `projectSlug`, `environment` y `location`. Para tenerlo, cambia en tu copia de `bootstrap/azure/main.bicep` los valores por defecto de `budgetAmount` y `budgetEmails`, y vuelve a compilar.

### Mantener el bootstrap

Se despliega `main.json`, no el Bicep. Después de cambiar un `.bicep`:

```
az bicep build --file bootstrap/azure/main.bicep --outfile bootstrap/azure/main.json
```

El flujo `validar` falla si `main.json` no corresponde a `main.bicep`, o si la plantilla trae credenciales federadas, scripts de despliegue o plantillas remotas. Cambiar cualquier archivo de la carpeta cambia su huella: `vex run` se detendrá y pedirá repetir `vex bootstrap <ambiente>`.

## Qué crea el pipeline y cuánto cuesta

`supply` crea en el grupo de carga:

| Recurso | Costo aproximado |
|---|---|
| Registro de contenedores, SKU Basic | US$ 5 al mes |
| Entorno de Container Apps (consumo, sin Log Analytics) | sin costo fijo |
| Container App: 1 vCPU, 2 GiB, de 0 a 3 réplicas | según uso; con 0 réplicas mínimas escala a cero |

El almacenamiento del estado cuesta céntimos al mes. Las identidades, los grupos, el candado y el presupuesto no tienen costo. Son cifras orientativas: revisa la calculadora de Azure para tu región.

El tamaño de la app se cambia en `variables/app.yaml`.

## Requisitos de la aplicación

- Proyecto Maven con Spring Boot 3.2 o posterior y Java 17. El `Dockerfile` arranca con `org.springframework.boot.loader.launch.JarLauncher`; en versiones anteriores la clase es `org.springframework.boot.loader.JarLauncher`.
- `spring-boot-starter-actuator`: el paso `deploy` comprueba `/actuator/health`.
- La app escucha en el puerto 8080.

## Variables que entrega la CLI

Los pasos de nube empiezan con `vex-azure-login` y usan estas variables de entorno del contrato `azure/v1`:

| Variable | Salida del bootstrap |
|---|---|
| `VEX_AZURE_RESOURCE_GROUP` | `resourceGroup` |
| `VEX_AZURE_LOCATION` | la región elegida en `vex bootstrap` |
| `VEX_AZURE_STATE_ACCOUNT`, `VEX_AZURE_STATE_CONTAINER` | `stateAccount`, `stateContainer` |
| `VEX_AZURE_PULL_IDENTITY_ID` | `pullIdentityId` |

Terraform recibe tenant, suscripción, cliente y OIDC por las variables `ARM_*` del contrato. El provider `azurerm ~> 4.57` debe estar en la imagen de runtime (`vex-runtime-springboot-azure-starter`).

## Al reconectar

Si conectas el ambiente a otra suscripción u otro grupo de recursos, los pasos `supply`, `package` y `deploy` se vuelven a ejecutar aunque el pipeline no haya cambiado: la conexión entra en la huella de sus variables. Por eso los tres conservan `variables` en sus reglas de `config.yaml`; un paso de nube que la quite pierde esa protección.

## Desconectar

```
vex disconnect <ambiente>
```

Revoca la conexión y borra la credencial federada `vex-oidc`: desde ese momento el pipeline no puede entrar a tu suscripción. **No borra nada más**: los recursos y los roles son de quien aplicó el bootstrap. Siguen existiendo, y algunos cuestan:

- el grupo de carga con el registro, el entorno y la app;
- el grupo de identidades con sus dos identidades, el estado de Terraform y el candado;
- las asignaciones de rol;
- el presupuesto, si lo creaste.

`vex disconnect` imprime los comandos para borrarlos. Son estos:

```
az group delete --name rg-vex-<slug>-<ambiente>
az lock delete --name vex-protect-identities --resource-group rg-vex-<slug>-<ambiente>-id
az group delete --name rg-vex-<slug>-<ambiente>-id
az consumption budget delete --budget-name vex-<slug>-<ambiente>
```
