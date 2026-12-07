using Microsoft.EntityFrameworkCore;
using Salzee.Data;

namespace Salzee.Services
{
    /// <summary>
    /// Ensures dbo.UserRoles exists and Software ACL role is present (multi-role support).
    /// </summary>
    public static class UserRolesSchemaEnsurer
    {
        public static async Task EnsureAsync(PMSDbContext context)
        {
            await context.Database.ExecuteSqlRawAsync(CreateTableSql);
            await context.Database.ExecuteSqlRawAsync(SeedSoftwareRoleSql);
            await context.Database.ExecuteSqlRawAsync(BackfillSql);
        }

        private const string CreateTableSql = @"
IF OBJECT_ID(N'[dbo].[UserRoles]', N'U') IS NULL
BEGIN
    CREATE TABLE [dbo].[UserRoles] (
        [UserID] CHAR(10) NOT NULL,
        [RoleID] CHAR(10) NOT NULL,
        CONSTRAINT [PK_UserRoles] PRIMARY KEY ([UserID], [RoleID])
    );

    ALTER TABLE [dbo].[UserRoles] WITH NOCHECK ADD CONSTRAINT [FK_UserRoles_Users]
        FOREIGN KEY ([UserID]) REFERENCES [dbo].[Users]([UserID]) ON DELETE CASCADE;

    ALTER TABLE [dbo].[UserRoles] WITH NOCHECK ADD CONSTRAINT [FK_UserRoles_ACL]
        FOREIGN KEY ([RoleID]) REFERENCES [dbo].[ACL]([RoleID]);
END;";

        private const string SeedSoftwareRoleSql = @"
IF OBJECT_ID(N'[dbo].[ACL]', N'U') IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM [dbo].[ACL] WHERE [RoleID] = N'SOFT001' OR [RoleName] = N'Software')
BEGIN
    INSERT INTO [dbo].[ACL] ([RoleID], [RoleName], [Permissions])
    VALUES (N'SOFT001', N'Software', N'All');
END;";

        private const string BackfillSql = @"
IF OBJECT_ID(N'[dbo].[UserRoles]', N'U') IS NOT NULL
BEGIN
    INSERT INTO [dbo].[UserRoles] ([UserID], [RoleID])
    SELECT u.[UserID], u.[RoleID]
    FROM [dbo].[Users] u
    WHERE u.[RoleID] IS NOT NULL
      AND LTRIM(RTRIM(u.[RoleID])) <> N''
      AND NOT EXISTS (
          SELECT 1 FROM [dbo].[UserRoles] ur
          WHERE ur.[UserID] = u.[UserID] AND ur.[RoleID] = u.[RoleID]
      );
END;";
    }
}
