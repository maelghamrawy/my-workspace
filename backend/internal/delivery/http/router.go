package httpdelivery

import (
	"github.com/gin-gonic/gin"

	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

func NewRouter(authUC *usecase.AuthUsecase, workspaceUC *usecase.WorkspaceUsecase, jwt *authjwt.Manager) *gin.Engine {
	r := gin.New()
	r.Use(gin.Recovery(), gin.Logger())

	authH := NewAuthHandlers(authUC)
	wsH := NewWorkspaceHandlers(workspaceUC)

	v1 := r.Group("/v1")
	{
		v1.POST("/auth/register", authH.Register)
		v1.POST("/auth/login", authH.Login)
		v1.POST("/auth/refresh", authH.Refresh)

		authed := v1.Group("/")
		authed.Use(AuthMiddleware(jwt))
		{
			authed.GET("/me", authH.Me)
			authed.PATCH("/me", authH.UpdateMe)

			authed.GET("/workspaces", wsH.List)
			authed.POST("/workspaces", wsH.Create)
			authed.POST("/workspaces/join", wsH.Join)

			member := authed.Group("/workspaces/:workspace_id")
			member.Use(MembershipMiddleware(workspaceUC))
			{
				member.GET("", wsH.Get)
				member.PATCH("", wsH.Update)
				member.DELETE("", wsH.Delete)
				member.GET("/members", wsH.Members)
			}
		}
	}

	r.GET("/healthz", func(c *gin.Context) { c.JSON(200, gin.H{"status": "ok"}) })
	return r
}
