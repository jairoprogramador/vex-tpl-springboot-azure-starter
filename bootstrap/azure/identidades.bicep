// Grupo de recursos de identidades: las dos identidades del pipeline y el
// candado que las protege. Ninguna recibe aquí una credencial federada.
param location string
param baseName string
param tags object

var managedIdentityOperator = 'f1a07417-d97a-45cb-824c-7a7467783830'

// Con la que el pipeline entra a Azure (vex le añade después la credencial federada).
resource deploy 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${baseName}-deploy'
  location: location
  tags: tags
}

// Con la que la aplicación descarga su imagen del registro. No tiene credenciales:
// solo sirve asignada a un recurso de Azure.
resource pull 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${baseName}-pull'
  location: location
  tags: tags
}

// La identidad de despliegue puede asignar `pull` a la aplicación, pero no
// cambiarle credenciales ni permisos.
resource deployAssignsPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(pull.id, deploy.id, managedIdentityOperator)
  scope: pull
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', managedIdentityOperator)
    principalId: deploy.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource protectIdentities 'Microsoft.Authorization/locks@2020-05-01' = {
  name: 'vex-protect-identities'
  properties: {
    level: 'CanNotDelete'
    notes: 'Identidades del pipeline de vex: no borrar a mano.'
  }
}

output deployIdentityId string = deploy.id
output deployClientId string = deploy.properties.clientId
output deployPrincipalId string = deploy.properties.principalId
output pullIdentityId string = pull.id
output pullClientId string = pull.properties.clientId
output pullPrincipalId string = pull.properties.principalId
