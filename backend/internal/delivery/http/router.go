package httpdelivery

import (
	"github.com/gin-gonic/gin"

	"github.com/maelghamrawy/my-workspace/backend/internal/delivery/ws"
	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type Deps struct {
	Auth       *usecase.AuthUsecase
	Workspaces *usecase.WorkspaceUsecase
	Staples    *usecase.StapleUsecase
	Orders     *usecase.OrderUsecase
	JWT        *authjwt.Manager
	WS         *ws.Handler
}

func NewRouter(deps Deps) *gin.Engine {
	r := gin.New()
	r.Use(gin.Recovery(), gin.Logger())

	authH := NewAuthHandlers(deps.Auth)
	wsH := NewWorkspaceHandlers(deps.Workspaces)
	stapleH := NewStapleHandlers(deps.Staples)
	orderH := NewOrderHandlers(deps.Orders)

	v1 := r.Group("/v1")
	{
		v1.POST("/auth/register", authH.Register)
		v1.POST("/auth/login", authH.Login)
		v1.POST("/auth/refresh", authH.Refresh)

		if deps.WS != nil {
			v1.GET("/ws", deps.WS.Connect)
		}

		authed := v1.Group("/")
		authed.Use(AuthMiddleware(deps.JWT))
		{
			authed.GET("/me", authH.Me)
			authed.PATCH("/me", authH.UpdateMe)

			authed.GET("/workspaces", wsH.List)
			authed.POST("/workspaces", wsH.Create)
			authed.POST("/workspaces/join", wsH.Join)
			authed.GET("/orders/pending", orderH.ListPending)

			member := authed.Group("/workspaces/:workspace_id")
			member.Use(MembershipMiddleware(deps.Workspaces))
			{
				member.GET("", wsH.Get)
				member.PATCH("", wsH.Update)
				member.DELETE("", wsH.Delete)
				member.GET("/members", wsH.Members)

				member.GET("/staples", stapleH.List)
				member.POST("/staples", stapleH.Create)
				member.PATCH("/staples/:staple_id", stapleH.Update)
				member.DELETE("/staples/:staple_id", stapleH.Delete)

				member.GET("/orders", orderH.List)
				member.POST("/orders", orderH.Create)
				member.PATCH("/orders/:order_id", orderH.Update)
				member.POST("/orders/:order_id/purchase", orderH.Purchase)
				member.DELETE("/orders/:order_id", orderH.Delete)
			}
		}
	}

	r.GET("/healthz", func(c *gin.Context) { c.JSON(200, gin.H{"status": "ok"}) })
	return r
}
