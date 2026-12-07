using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Salzee.Models
{
    /// <summary>
    /// Extra / multi-role assignment. Users.RoleID remains the primary role for legacy code;
    /// UserRoles holds all roles (including the primary) for IsInRole checks.
    /// </summary>
    [Table("UserRoles")]
    public class UserRole
    {
        [StringLength(10)]
        public string UserID { get; set; } = string.Empty;

        [StringLength(10)]
        public string RoleID { get; set; } = string.Empty;

        [ForeignKey(nameof(UserID))]
        public virtual User? User { get; set; }

        [ForeignKey(nameof(RoleID))]
        public virtual ACL? Role { get; set; }
    }
}
