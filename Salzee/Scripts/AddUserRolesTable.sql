-- Multi-role support: UserRoles + Software ACL role
IF NOT EXISTS (SELECT 1 FROM sys.tables WHERE name = N'UserRoles' AND schema_id = SCHEMA_ID(N'dbo'))
BEGIN
    CREATE TABLE [dbo].[UserRoles] (
        [UserID] CHAR(10) NOT NULL,
        [RoleID] CHAR(10) NOT NULL,
        CONSTRAINT [PK_UserRoles] PRIMARY KEY ([UserID], [RoleID]),
        CONSTRAINT [FK_UserRoles_Users] FOREIGN KEY ([UserID]) REFERENCES [dbo].[Users]([UserID]),
        CONSTRAINT [FK_UserRoles_ACL] FOREIGN KEY ([RoleID]) REFERENCES [dbo].[ACL]([RoleID])
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM [dbo].[ACL] WHERE [RoleID] = N'SOFT001' OR [RoleName] = N'Software')
BEGIN
    INSERT INTO [dbo].[ACL] ([RoleID], [RoleName], [Permissions])
    VALUES (N'SOFT001', N'Software', N'All');
END
GO

-- Backfill primary RoleID into UserRoles where missing
INSERT INTO [dbo].[UserRoles] ([UserID], [RoleID])
SELECT u.[UserID], u.[RoleID]
FROM [dbo].[Users] u
WHERE u.[RoleID] IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM [dbo].[UserRoles] ur
      WHERE ur.[UserID] = u.[UserID] AND ur.[RoleID] = u.[RoleID]
  );
GO
