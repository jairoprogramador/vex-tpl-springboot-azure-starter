// Grupo de recursos de carga: aquí crea el pipeline la infraestructura de la
// aplicación. Este módulo solo da los permisos sobre él.
param deployPrincipalId string
param pullPrincipalId string

var contributor = 'b24988ac-6180-42a0-ab88-20f7382dd24c'
var acrPull = '7f951dda-4ed3-4680-a7ca-43fe172d538d'

resource deployManagesWorkload 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, deployPrincipalId, contributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', contributor)
    principalId: deployPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Sobre el grupo y no sobre el registro, porque el registro aún no existe: lo
// crea el paso supply. Así el pipeline no necesita poder asignar roles.
resource pullReadsImages 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, pullPrincipalId, acrPull)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPull)
    principalId: pullPrincipalId
    principalType: 'ServicePrincipal'
  }
}
