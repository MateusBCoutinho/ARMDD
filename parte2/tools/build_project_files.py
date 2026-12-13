"""Create the Visual Studio project from the actual SSIS deployment manifest."""
from pathlib import Path
import zipfile,xml.etree.ElementTree as E
root=Path(__file__).resolve().parents[1]/'ssis'
with zipfile.ZipFile(root/'MoreRhythm.ispac') as z:
    manifest=z.read('@Project.manifest').decode('utf-8')
    (root/'Project.params').write_bytes(z.read('Project.params'))
project='''<?xml version="1.0" encoding="utf-8"?>
<Project xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<DeploymentModel>Project</DeploymentModel><ProductVersion>16.0.0.0</ProductVersion><SchemaVersion>9.0.1.0</SchemaVersion>
<Database><Name>MoreRhythm.database</Name><FullPath>MoreRhythm.database</FullPath></Database>
<DataSources/><DataSourceViews/><DeploymentModelSpecificContent><Manifest>'''+manifest+'''</Manifest></DeploymentModelSpecificContent>
<ControlFlowParts/><Miscellaneous/>
<Configurations><Configuration><Name>Development</Name><Options><OutputPath>bin</OutputPath><ConnectionMappings/><ConnectionProviderMappings/><ConnectionSecurityMappings/><DatabaseStorageLocations/><TargetServerVersion>SQLServer2022</TargetServerVersion><AzureMode>false</AzureMode><ParameterConfigurationValues/></Options></Configuration></Configurations>
</Project>'''
E.fromstring(project)
(root/'MoreRhythm.dtproj').write_text(project,encoding='utf-8')
(root/'MoreRhythm.database').write_text('''<Database xmlns="http://schemas.microsoft.com/analysisservices/2003/engine"><ID>MoreRhythm</ID><Name>MoreRhythm</Name><State>Unprocessed</State></Database>''',encoding='utf-8')
(root/'MoreRhythm.sln').write_text('''Microsoft Visual Studio Solution File, Format Version 12.00
# Visual Studio Version 17
VisualStudioVersion = 17.0.31903.59
MinimumVisualStudioVersion = 10.0.40219.1
Project("{159641D6-6404-4A2A-AE62-294DE0FE8301}") = "MoreRhythm", "MoreRhythm.dtproj", "{C751593C-B027-4F37-B6C5-8E3DE0091943}"
EndProject
Global
 GlobalSection(SolutionConfigurationPlatforms) = preSolution
  Development|Default = Development|Default
 EndGlobalSection
 GlobalSection(ProjectConfigurationPlatforms) = postSolution
  {C751593C-B027-4F37-B6C5-8E3DE0091943}.Development|Default.ActiveCfg = Development
  {C751593C-B027-4F37-B6C5-8E3DE0091943}.Development|Default.Build.0 = Development
 EndGlobalSection
EndGlobal
''',encoding='utf-8')
print('Visual Studio solution and project generated from deployment metadata.')

(root/'MoreRhythm.dtproj.user').write_text('<?xml version="1.0" encoding="utf-8"?>\n<DataTransformationsUserConfiguration>\n  <Configurations>\n    <Configuration>\n      <Name>Development</Name>\n      <Options>\n        <StartObjectID>Main.dtsx</StartObjectID>\n      </Options>\n    </Configuration>\n  </Configurations>\n</DataTransformationsUserConfiguration>\n',encoding='utf-8')
